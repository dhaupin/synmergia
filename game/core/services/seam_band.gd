## SeamBand - the SEAM READ law for two shards (the first hop of the
## 50 shards x 100 design, T0G33P-SYN-8ZKNJ).
##
## A client standing on a shard boundary has an AOI box that spans chunks the
## seat shard does not own, and `TickService._compute_aoi_diff` boxes only the
## LOCAL tree -- so those chunks return nothing. That is not a cost, it is a
## hole: the client sees a hard edge at the seam.
##
## This file owns the whole read, in one place:
##   * the SEAM LAW -- which chunks are foreign, which side this shard stands
##     on, and who the partner is (a PAIR: two shards, one seam; a fleet needs
##     routing and this is not it);
##   * the ROW SELECTION -- a T3 subtree filtered to a chunk box, in the
##     four-slot row shape the transport already carries
##     (`[path, old_hash, new_hash, value_bytes]`, T3 diff rows);
##   * the two MESH DOORS and their counters -- `Reader` (the seat asks and
##     holds what came back) and `Owner` (the neighbour answers, as a DELTA
##     after the first borrow).
##
## THE BOX LIST (T0G3AM-SYN-C347A). A request carries EVERY crossing client's
## box, `[[client_id, [min_cx, max_cx, min_cz, max_cz]], ...]`, and ONE union
## box. That is what makes N boundary clients cost one message instead of N:
##   * the owner reads the UNION once -- one tree diff, one hash_subtree, one
##     encode -- and answers ONE band, because boxes on a seam overlap (clients
##     stand metres apart inside 250 m boxes) and a per-box answer re-sends the
##     shared rows;
##   * the seat SPLITS the answer back per client box in memory
##     (`Reader.rows_for_box`), which costs no message and no tree read.
## The batch also makes the DELTA law sound: the owner keeps one baseline root
## per REQUESTER, so N per-client requests in one tick stole each other's
## baseline (only the first got a full band, the rest got deltas that did not
## contain their rows). One request per pair per tick, one baseline.
##
## It is a HELPER, not a service: no autoload, no _ready, no tree dependency.
## Statics plus two inner classes, so a script-mode harness process builds the
## same objects the game does.
##
## The BUDGET is not here. A band request is charged to the coordinator's
## `coordinator_tick` (COORD_ROUTE_READ_MAX_US); a zero budget refuses every
## request BY NAME (REFUSE_BUDGET) and the refusal is counted on BOTH sides, so
## the foreign half is absent AND counted -- the fails-first door.
extends RefCounted
class_name SeamBand

const MSG_REQUEST := "band_request"
const MSG_REPLY := "band_reply"
const MSG_REFUSED := "band_refused"

const REFUSE_BUDGET := "read_budget_spent"
const REFUSE_NO_OWNER := "no_owner"
const REFUSE_NO_TREE := "no_tree"
const REFUSE_BAD_BOX := "bad_box"
const REFUSE_NO_CODEC := "no_codec"
const REFUSE_SELF := "self_read"

## Requests ride ONE coordinator topic; the coordinator resolves the owner and
## forwards to the owner's shard topic. Replies come back the same way, so the
## read is charged where the budget lives.
const TOPIC_BAND := "coordinator:band"

## A refresh issued before the last one answered only queues mail the seat
## cannot use yet, so one request is in flight per peer.
const INFLIGHT_MS: int = 250
## The seam defaults to the origin plane; SHARD_SEAM_X moves it (metres).
const SEAM_ENV := "SHARD_SEAM_X"

## The seam plane in metres (data, not code: an env knob for the harness).
static func seam_x() -> float:
	var raw := OS.get_environment(SEAM_ENV).strip_edges()
	if raw.is_empty() or not raw.is_valid_float():
		return 0.0
	return float(raw)


## The chunk that starts on the seam's east side. West owns `cx < seam_cx`,
## east owns `cx >= seam_cx`, so a seam at x=0 splits chunk -1 from chunk 0.
static func seam_chunk(chunk_size: int) -> int:
	return int(floor(seam_x() / float(maxi(1, chunk_size))))


## Which side of the seam a shard stands on. The pair's ids decide it (the
## lower id is west), so both shards derive the same answer from the same two
## strings with no extra message.
static func own_west(shard_id: String, partner_id: String) -> bool:
	return shard_id < partner_id


## The FOREIGN half of an AOI box, or [] when the box does not cross the seam.
## `aoi_box` is `[min_cx, max_cx, min_cz, max_cz]`.
static func foreign_box(aoi_box: Array, seam_cx: int, is_west: bool) -> Array:
	if aoi_box.size() < 4:
		return []
	var min_cx: int = int(aoi_box[0])
	var max_cx: int = int(aoi_box[1])
	var min_cz: int = int(aoi_box[2])
	var max_cz: int = int(aoi_box[3])
	if is_west:
		if max_cx < seam_cx:
			return []
		return [maxi(seam_cx, min_cx), max_cx, min_cz, max_cz]
	if min_cx > seam_cx - 1:
		return []
	return [min_cx, mini(seam_cx - 1, max_cx), min_cz, max_cz]


## The chunk key a row rides, or "" when the row carries no position. ONE
## reader of the spatial convention `_build_aoi_index` already uses.
static func chunk_key_of_row(entry: Variant, chunk_size: int) -> String:
	if not (entry is Array) or (entry as Array).size() < 4:
		return ""
	var value_bytes: Variant = (entry as Array)[3]
	if not (value_bytes is PackedByteArray) or (value_bytes as PackedByteArray).is_empty():
		return ""
	var value: Variant = bytes_to_var(value_bytes)
	if not (value is Dictionary) or not (value as Dictionary).has("position_x"):
		return ""
	var d: Dictionary = value
	var cx: int = int(floor(float(d.get("position_x", 0.0)) / float(chunk_size)))
	var cz: int = int(floor(float(d.get("position_z", 0.0)) / float(chunk_size)))
	return "%d_%d" % [cx, cz]


## A row rides the box when its OWN chunk falls inside it. Non-spatial rows are
## never borrowed: they already reach the client from its own shard.
static func row_in_box(entry: Variant, chunk_box: Array, chunk_size: int) -> bool:
	var key := chunk_key_of_row(entry, chunk_size)
	if key.is_empty():
		return false
	var parts: PackedStringArray = key.split("_")
	if parts.size() != 2:
		return false
	var cx: int = int(parts[0])
	var cz: int = int(parts[1])
	return cx >= int(chunk_box[0]) and cx <= int(chunk_box[1]) \
		and cz >= int(chunk_box[2]) and cz <= int(chunk_box[3])


static func rows_in_box(rows: Array, chunk_box: Array, chunk_size: int) -> Array:
	var out: Array = []
	for entry in rows:
		if row_in_box(entry, chunk_box, chunk_size):
			out.append(entry)
	return out


## The bytes a row set costs on the wire, counted on the same three byte fields
## the codec encodes.
static func rows_bytes(rows: Array) -> int:
	var total: int = 0
	for entry in rows:
		if not (entry is Array):
			continue
		var row: Array = entry
		for i in range(1, mini(4, row.size())):
			var field: Variant = row[i]
			if field is PackedByteArray:
				total += (field as PackedByteArray).size()
	return total


## The transport's ONE byte codec (NetworkManager), resolved at runtime so a
## script-mode process can call it too. A band row and a tick row go over the
## wire through the same function or the two shapes drift.
static func _codec() -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if not (loop is SceneTree):
		return null
	var root: Window = (loop as SceneTree).root
	if root == null:
		return null
	return root.get_node_or_null("NetworkManager")


static func encode_rows(rows: Array) -> Array:
	if rows.is_empty():
		return []
	var codec := _codec()
	if codec == null:
		return []
	var wrapped: Dictionary = codec.encode_wire_payload({"diff": rows})
	var out: Variant = wrapped.get("diff", [])
	return out if out is Array else []


static func decode_rows(rows: Array) -> Dictionary:
	if rows.is_empty():
		return {"ok": true, "rows": []}
	var codec := _codec()
	if codec == null:
		return {"ok": false, "rows": []}
	var wrapped: Dictionary = codec.decode_wire_payload({"diff": rows})
	var out: Variant = wrapped.get("diff", [])
	return {"ok": true, "rows": out if out is Array else []}


## === The BOX LIST: one request per PAIR per tick ===
## An entry is `[client_id, box]`; a bare box is also accepted (a caller with a
## single client passes `[[id, box]]`), so a box list has one reader.

## The box an entry carries, as `[min_cx, max_cx, min_cz, max_cz]`, or [] when
## the entry carries no usable box.
static func box_of(entry: Variant) -> Array:
	if not (entry is Array):
		return []
	var arr: Array = entry
	if arr.size() == 2 and arr[1] is Array:
		var inner: Array = arr[1]
		if inner.size() >= 4:
			return [int(inner[0]), int(inner[1]), int(inner[2]), int(inner[3])]
		return []
	if arr.size() >= 4:
		return [int(arr[0]), int(arr[1]), int(arr[2]), int(arr[3])]
	return []


## The client a box-list entry belongs to, or "" for a bare box.
static func client_of(entry: Variant) -> String:
	if entry is Array:
		var arr: Array = entry
		if arr.size() == 2 and arr[1] is Array:
			return str(arr[0])
	return ""


## The UNION of every box in the list: the one box the owner selects against.
static func union_boxes(boxes: Array) -> Array:
	var out: Array = []
	for entry in boxes:
		var box: Array = box_of(entry)
		if box.is_empty():
			continue
		if out.is_empty():
			out = [box[0], box[1], box[2], box[3]]
			continue
		out[0] = mini(int(out[0]), int(box[0]))
		out[1] = maxi(int(out[1]), int(box[1]))
		out[2] = mini(int(out[2]), int(box[2]))
		out[3] = maxi(int(out[3]), int(box[3]))
	return out


## === The seat's half: ask with a BOX LIST, and hold what came back ===
class Reader:
	var requests: int = 0
	var coalesced: int = 0
	var replies: int = 0
	var refusals: int = 0
	var last_refusal: String = ""
	## The batch receipt: client boxes asked for, and the messages it took.
	## `boxes_carried / requests` is the number this hop exists to raise.
	var boxes_carried: int = 0
	var rows_received: int = 0
	var bytes_borrowed: int = 0
	var deltas_applied: int = 0
	var fulls_applied: int = 0
	## Rows thrown away: a refusal (or an undecodable answer) drops the band the
	## seat held, because a stale band would make the fails-first leg vacuous.
	var dropped: int = 0
	## pair -> {rows: {path: row}, full: bool}. A FULL answer replaces the set, a
	## DELTA merges into it -- a band does not vanish on the first unchanged tick.
	var _held: Dictionary = {}
	var _inflight: Dictionary = {}
	var _seq: int = 0

	## Ask the partner for the foreign band of EVERY crossing client at once.
	## Returns {ok, req_id, boxes, chunk_box}; a coalesced ask is a no-op, not a
	## failure.
	func request(bus, from_shard: String, owner_shard: String, scope: String, boxes: Array, pair: String) -> Dictionary:
		if bus == null:
			return {"ok": false, "reason": SeamBand.REFUSE_NO_OWNER}
		if owner_shard.is_empty():
			return {"ok": false, "reason": SeamBand.REFUSE_NO_OWNER}
		if owner_shard == from_shard:
			return {"ok": false, "reason": SeamBand.REFUSE_SELF}
		var union: Array = SeamBand.union_boxes(boxes)
		if union.is_empty():
			return {"ok": false, "reason": SeamBand.REFUSE_BAD_BOX}
		var now: int = Time.get_ticks_msec()
		var pending: Variant = _inflight.get(pair)
		if pending is Dictionary:
			var p: Dictionary = pending
			if now - int(p.get("at_ms", 0)) < SeamBand.INFLIGHT_MS:
				coalesced += 1
				return {"ok": true, "coalesced": true}
		_seq += 1
		var req_id := "%s:%d" % [from_shard, _seq]
		_inflight[pair] = {"req_id": req_id, "at_ms": now}
		var sent: int = bus.publish(SeamBand.TOPIC_BAND, {
			"kind": SeamBand.MSG_REQUEST,
			"req_id": req_id,
			"from_shard": from_shard,
			"owner_shard": owner_shard,
			"scope": scope,
			"chunk_box": union,
			"boxes": boxes,
			"peer": pair,
		})
		requests += 1
		boxes_carried += boxes.size()
		return {"ok": sent > 0, "req_id": req_id, "sent": sent, "boxes": boxes.size(), "chunk_box": union}

	## Apply one inbound message (a reply or a refusal) for this shard.
	func apply(msg: Dictionary) -> bool:
		var pair := str(msg.get("peer", ""))
		match str(msg.get("kind", "")):
			SeamBand.MSG_REPLY:
				var decoded: Dictionary = SeamBand.decode_rows(msg.get("diff", []))
				if not bool(decoded.get("ok", false)):
					refusals += 1
					last_refusal = SeamBand.REFUSE_NO_CODEC
					dropped += _clear(pair)
					_inflight.erase(pair)
					return false
				var rows: Array = decoded.get("rows", [])
				var held: Dictionary = _held.get(pair, {})
				if bool(msg.get("delta", false)) and bool(held.get("full", false)):
					_merge_delta(pair, rows)
					deltas_applied += 1
				else:
					_replace(pair, rows)
					fulls_applied += 1
				rows_received += rows.size()
				bytes_borrowed += int(msg.get("bytes", 0))
				replies += 1
				_inflight.erase(pair)
				return true
			SeamBand.MSG_REFUSED:
				refusals += 1
				last_refusal = str(msg.get("reason", ""))
				dropped += _clear(pair)
				_inflight.erase(pair)
				return false
		return false

	## A DELTA says what CHANGED, so it merges by PATH. A row whose new_hash is
	## null was deleted on the owner, so it leaves the band.
	func _merge_delta(pair: String, rows: Array) -> void:
		var held: Dictionary = _held.get(pair, {})
		var by_path: Dictionary = held.get("rows", {})
		for entry in rows:
			if not (entry is Array) or (entry as Array).size() < 4:
				continue
			var row: Array = entry
			var path := str(row[0])
			if row[2] == null:
				by_path.erase(path)
			else:
				by_path[path] = row
		_held[pair] = {"rows": by_path, "full": true}

	func _replace(pair: String, rows: Array) -> void:
		var by_path: Dictionary = {}
		for entry in rows:
			if not (entry is Array) or (entry as Array).size() < 4:
				continue
			by_path[str((entry as Array)[0])] = entry
		_held[pair] = {"rows": by_path, "full": true}

	## Drop a pair's band; returns how many rows that threw away.
	func _clear(pair: String) -> int:
		var held: Variant = _held.get(pair)
		if not (held is Dictionary):
			return 0
		var by_path: Dictionary = (held as Dictionary).get("rows", {})
		var n: int = by_path.size()
		_held.erase(pair)
		return n

	## Everything held for a pair, in path order so a receipt is deterministic.
	func borrowed_rows(pair: String) -> Array:
		var held: Variant = _held.get(pair)
		if not (held is Dictionary):
			return []
		var by_path: Dictionary = (held as Dictionary).get("rows", {})
		var paths: Array = by_path.keys()
		paths.sort()
		var out: Array = []
		for path in paths:
			out.append(by_path[path])
		return out

	func held_count(pair: String) -> int:
		var held: Variant = _held.get(pair)
		if not (held is Dictionary):
			return 0
		var by_path: Dictionary = (held as Dictionary).get("rows", {})
		return by_path.size()

	## The seat's HALF of the batch: the union band the owner answered, split to
	## one client's box. No message and no tree read -- a filter over rows already
	## in hand.
	func rows_for_box(pair: String, chunk_box: Array, chunk_size: int) -> Array:
		var rows: Array = borrowed_rows(pair)
		if rows.is_empty() or chunk_box.size() < 4:
			return []
		return SeamBand.rows_in_box(rows, chunk_box, chunk_size)

	func in_flight() -> int:
		return _inflight.size()

	func counters() -> Dictionary:
		return {
			"requests": requests,
			"coalesced": coalesced,
			"replies": replies,
			"refusals": refusals,
			"last_refusal": last_refusal,
			"boxes_carried": boxes_carried,
			"rows_received": rows_received,
			"bytes_borrowed": bytes_borrowed,
			"deltas_applied": deltas_applied,
			"fulls_applied": fulls_applied,
			"dropped": dropped,
			"in_flight": _inflight.size(),
		}


## === The neighbour's half: answer ONE band for the UNION, a DELTA after the first ===
class Owner:
	var served: int = 0
	var boxes_served: int = 0
	var rows_served: int = 0
	var bytes_served: int = 0
	## What the SAME answer would have cost one box at a time: boxes on a seam
	## overlap, so a per-box answer re-sends the shared rows. This is the union's
	## saving, counted in row payload bytes.
	var bytes_per_box: int = 0
	var refusals: int = 0
	var last_refusal: String = ""
	var deltas: int = 0
	var fulls: int = 0
	var tombstone_rows: int = 0
	## The rows this owner last TOLD a requester, by path. A DELETED row carries no
	## position, so the box test cannot place it from the diff alone: it is placed
	## by where the band said it was, without which a deleted row would linger in
	## the seat's band forever (one band per pair means the delta is the only
	## update path).
	var _last_sent: Dictionary = {}
	## requester shard -> the root it was last answered at, so the next answer is
	## the rows that CHANGED, not the band again. ONE baseline per request: a batch
	## request is what makes that sound.
	var _last_root: Dictionary = {}

	## Answer one request. `tree` is the local T3, `owner_shard` this shard's id.
	func serve(bus, msg: Dictionary, tree, chunk_size: int, owner_shard: String) -> Dictionary:
		var from_shard := str(msg.get("from_shard", ""))
		var req_id := str(msg.get("req_id", ""))
		var boxes_value: Variant = msg.get("boxes", [])
		var boxes: Array = boxes_value if boxes_value is Array else []
		var union_value: Variant = msg.get("chunk_box", [])
		var union: Array = union_value if union_value is Array else []
		if union.size() < 4:
			union = SeamBand.union_boxes(boxes)
		var scope := str(msg.get("scope", ""))
		var refuse := ""
		if tree == null:
			refuse = SeamBand.REFUSE_NO_TREE
		elif union.size() < 4:
			refuse = SeamBand.REFUSE_BAD_BOX
		if refuse != "":
			refusals += 1
			last_refusal = refuse
			_refuse(bus, from_shard, req_id, refuse, str(msg.get("peer", "")))
			return {"ok": false, "reason": refuse}
		var current: PackedByteArray = tree.hash_subtree("")
		var delta: bool = _last_root.has(from_shard)
		var source: Array = []
		if delta:
			source = tree.diff(_last_root[from_shard], current)
			deltas += 1
		else:
			source = tree.get_full_scope_snapshot(scope)
			fulls += 1
		_last_root[from_shard] = current
		## ONE selection against the UNION and ONE encode for every client inside it.
		## A tombstone keeps no position, so it rides when the LAST SENT band had it
		## inside the union -- that is the only way a deleted row leaves the seat.
		var sent: Dictionary = _last_sent.get(from_shard, {})
		var picked: Array = []
		for entry in source:
			if not (entry is Array) or (entry as Array).size() < 4:
				continue
			var row: Array = entry
			if row[2] == null:
				var prev: Variant = sent.get(str(row[0]))
				if prev is Array and SeamBand.row_in_box(prev, union, chunk_size):
					picked.append(row)
					tombstone_rows += 1
				continue
			if SeamBand.row_in_box(row, union, chunk_size):
				picked.append(row)
		## What the seat now holds, kept exactly as the seat keeps it.
		var now_sent: Dictionary = {}
		if delta:
			now_sent = (sent as Dictionary).duplicate()
		for entry in picked:
			var r: Array = entry
			if r[2] == null:
				now_sent.erase(str(r[0]))
			else:
				now_sent[str(r[0])] = r
		_last_sent[from_shard] = now_sent
		var encoded: Array = SeamBand.encode_rows(picked)
		var nbytes: int = SeamBand.rows_bytes(picked)
		var per_box_bytes: int = 0
		for entry in boxes:
			var box: Array = SeamBand.box_of(entry)
			if box.is_empty():
				continue
			per_box_bytes += SeamBand.rows_bytes(SeamBand.rows_in_box(picked, box, chunk_size))
		served += 1
		boxes_served += boxes.size()
		rows_served += picked.size()
		bytes_served += nbytes
		bytes_per_box += per_box_bytes
		var envelope := {
			"kind": SeamBand.MSG_REPLY,
			"req_id": req_id,
			"from_shard": owner_shard,
			"to_shard": from_shard,
			"peer": str(msg.get("peer", "")),
			"boxes": boxes,
			"rows": picked.size(),
			"bytes": nbytes,
			"bytes_per_box": per_box_bytes,
			"delta": delta,
			"diff": encoded,
		}
		if bus != null:
			bus.publish(SeamBand.TOPIC_BAND, envelope)
		return {
			"ok": true,
			"rows": picked.size(),
			"bytes": nbytes,
			"bytes_per_box": per_box_bytes,
			"boxes": boxes.size(),
			"delta": delta,
			"envelope": envelope,
		}

	## Forget a requester's root (it restarted, or the pair changed): the next
	## borrow is a full band instead of a delta against a tree it no longer has.
	func forget(requester: String) -> void:
		_last_root.erase(requester)

	func _refuse(bus, to_shard: String, req_id: String, reason: String, peer: String) -> void:
		if bus == null:
			return
		bus.publish(SeamBand.TOPIC_BAND, {
			"kind": SeamBand.MSG_REFUSED,
			"req_id": req_id,
			"to_shard": to_shard,
			"peer": peer,
			"reason": reason,
		})

	func counters() -> Dictionary:
		return {
			"served": served,
			"boxes_served": boxes_served,
			"rows_served": rows_served,
			"bytes_served": bytes_served,
			"bytes_per_box": bytes_per_box,
			"refusals": refusals,
			"last_refusal": last_refusal,
			"deltas": deltas,
			"fulls": fulls,
			"tombstone_rows": tombstone_rows,
		}
