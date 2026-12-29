## test_sigil_sinks.gd - the Concord SINK catalog is AUTHORED, and a missing
## record refuses the purchase by name (#186).
##
## `sigil_sink_service.gd` owned nine rows as a `const SINKS` Array: sink ids,
## prices in Concord Sigils, grant quantities and the shop's flavour copy. Those
## are content, so they live in `data/balance/sigil_sink_catalog.tres` and the
## service keeps the BEHAVIOUR (gate before books, debit, grant, refund, audit).
##
## Receipts (the issue's three, plus the move itself):
##   1. the nine rows are the code's rows, BYTE FOR BYTE -- this extraction is a
##      MOVE, not a retune, and `FORMER_ROWS` below is transcribed from the
##      service file as it stood before the extraction (`git show` at the commit
##      before it), not retyped by hand;
##   2. every sink id resolves to a real authored thing (a mount record, a title
##      record, or the Soulbinder's Ticket item) and every price is positive;
##   3. a missing or malformed record REFUSES -- `install(null)` is refused, a
##      malformed record is refused and the previous one stays in force, and the
##      service's buy door answers `no sink catalog record` instead of pricing
##      from a second table kept in code.
##
## DELIBERATELY NOT ASSERTED (the open design call in #186): four of the five
## priced mounts declare `source = MountSource.DROP` in their own records while
## the catalog's own copy said only VENDOR is sold here. This test REPORTS that
## split on every run instead of picking a side -- re-sourcing the mounts and
## relaxing the copy are both real answers, and the rows stay the code's rows
## until a human picks one.
##
## Run headless (the runner takes the name without `.gd`):
##
##   sh ./scripts/godot_test_runner.sh test_sigil_sinks -j 1
##
## Exit 0 = the catalog is authored, complete and refusing.
extends SceneTree

const Catalog = preload("res://core/schemas/sigil_sink_catalog_data.gd")
const SinkServicePath := "res://core/services/sigil_sink_service.gd"
const RECORD_PATH := "res://data/balance/sigil_sink_catalog.tres"
const SOULBIND_ITEM_PATH := "res://data/items/item_soulbind_ticket.tres"
const MOUNTS_DIR := "res://data/mounts/"
const TITLES_DIR := "res://data/titles/"
const ITEMS_DIR := "res://data/items/"

## MountSource.DROP / .VENDOR (core/schemas/mount_data.gd).
const MOUNT_SOURCE_DROP := 0
const MOUNT_SOURCE_VENDOR := 2

## The nine `const SINKS` rows as the service carried them, transcribed from
## `git show` of the service at the commit before this extraction. A row that
## differs here is a retune, and the issue asked for a move. The two title
## sink ids are the bare TitleData ids (T133: one id namespace everywhere;
## the old `title_*` sink ids were stripped on grant and split the namespace).
const FORMER_ROWS := [
	{"sink_id": "item_soulbind_ticket", "offer_id": "respawn_soulbind_ticket", "kind": 2, "sigils": 25, "quantity": 1,
		"display_name": "Soulbinder's Ticket",
		"detail": "One in-place resurrection: stand up where you fell (the sea's spot pays back a safe ground nearby), or pay it at a fallen ally when no healer reaches."},
	{"sink_id": "item_soulbind_ticket", "offer_id": "respawn_soulbind_eight", "kind": 2, "sigils": 150, "quantity": 8,
		"display_name": "Soulbinder's Slice (x8)",
		"detail": "Eight Soulbinder's Tickets for the price of six -- the raider's pocket set."},
	{"sink_id": "mount_meadow_pacer", "kind": 0, "sigils": 150, "quantity": 1,
		"display_name": "Meadow Pacer",
		"detail": "Every rider's first horse -- bought at the pillar shrine of the Concord."},
	{"sink_id": "mount_plains_runner", "kind": 0, "sigils": 250, "quantity": 1,
		"display_name": "Plains Runner",
		"detail": "The long-stride courier's horse of the plains roads."},
	{"sink_id": "mount_reef_glider", "kind": 0, "sigils": 400, "quantity": 1,
		"display_name": "Reef Glider",
		"detail": "A reef swimmer bred for the shiplanes; prefers a warm shallow."},
	{"sink_id": "mount_trench_wyrm", "kind": 0, "sigils": 650, "quantity": 1,
		"display_name": "Trench Wyrm",
		"detail": "Pressure-hardened deep swimmer; the underworld aquifers will still try to burn your boots."},
	{"sink_id": "mount_storm_lancer", "kind": 0, "sigils": 900, "quantity": 1,
		"display_name": "Storm Lancer",
		"detail": "The sky lancer of the storm roads -- fly over the storm, not into it."},
	{"sink_id": "pillarsworn", "kind": 1, "sigils": 200, "quantity": 1,
		"display_name": "Title: Pillarsworn",
		"detail": "Equips as a prefix or suffix; the Concord's sworn pillar attendee."},
	{"sink_id": "deepseabaron", "kind": 1, "sigils": 500, "quantity": 1,
		"display_name": "Title: Deep Sea Baron",
		"detail": "Equips as a prefix or suffix; a tallow-crown merchant of the Sundered Sea."},
]

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS  ", label)
	else:
		_fail += 1
		printerr("FAIL  ", label)


## A row as the catalog compares it: every key the code's rows carried, with the
## grant quantity defaulted the way the schema's validator reads it (a mount or
## title row legitimately authors no quantity).
func _norm(row) -> Dictionary:
	if not (row is Dictionary):
		return {}
	return {
		"offer_id": str(row.get("offer_id", row.get("sink_id", ""))),
		"sink_id": str(row.get("sink_id", "")),
		"kind": int(row.get("kind", -1)),
		"sigils": int(row.get("sigils", 0)),
		"quantity": int(row.get("quantity", 1)),
		"display_name": str(row.get("display_name", "")),
		"detail": str(row.get("detail", "")),
	}


func _run() -> void:
	await process_frame

	# --- 1. the move, byte for byte -----------------------------------------
	var record = load(RECORD_PATH)
	_check(record is Catalog, "the sink catalog record loads")
	if not (record is Catalog):
		_finish()
		return
	_check(str(record.get("id")) == Catalog.DATA_ID, "record id is '%s'" % Catalog.DATA_ID)
	_check(record.is_valid(), "record passes the structural gate")
	_check(record.sinks.size() == FORMER_ROWS.size(),
		"the record carries %d rows, the code carried %d" % [record.sinks.size(), FORMER_ROWS.size()])

	var authored: Array = record.rows()
	var formatted: int = 0
	var want: int = mini(authored.size(), FORMER_ROWS.size())
	for i in range(want):
		if _norm(authored[i]) == _norm(FORMER_ROWS[i]):
			formatted += 1
		else:
			printerr("  row %d differs: authored %s" % [i, str(_norm(authored[i]))])
			printerr("  row %d differs: former   %s" % [i, str(_norm(FORMER_ROWS[i]))])
	_check(formatted == want and want > 0,
		"every authored row is the code's row, byte for byte (%d/%d, MOVE not retune)" % [formatted, want])

	# --- 2. every id resolves, every price is positive ----------------------
	var resolved: int = 0
	var mounts_drop: int = 0
	var mounts_vendor: int = 0
	var titles: int = 0
	var respawns: int = 0
	var priced: int = 0
	for row in authored:
		var shaped := _norm(row)
		var sink_id := str(shaped["sink_id"])
		if int(shaped["sigils"]) > 0:
			priced += 1
		match int(shaped["kind"]):
			0:
				var mount_path: String = MOUNTS_DIR + sink_id + ".tres"
				if ResourceLoader.exists(mount_path):
					resolved += 1
					var mount = load(mount_path)
					if mount != null:
						var source: int = int(mount.get("source"))
						if source == MOUNT_SOURCE_DROP:
							mounts_drop += 1
						elif source == MOUNT_SOURCE_VENDOR:
							mounts_vendor += 1
			1:
				if ResourceLoader.exists(TITLES_DIR + "title_" + sink_id + ".tres"):
					resolved += 1
					titles += 1
			2:
				var item_path: String = ITEMS_DIR + sink_id + ".tres"
				if ResourceLoader.exists(item_path):
					resolved += 1
					respawns += 1
				else:
					printerr("  %s rides a missing item %s" % [sink_id, item_path])
			_:
				printerr("  %s rides kind %d, which has no grant leg" % [sink_id, int(shaped["kind"])])
	_check(resolved == authored.size(),
		"every sink id resolves to a real record (%d/%d: %d mounts, %d titles, %d respawn)" % [
			resolved, authored.size(), mounts_drop + mounts_vendor, titles, respawns])
	_check(priced == authored.size(),
		"every row carries a positive price (%d/%d)" % [priced, authored.size()])
	var respawn_targets: Array = []
	var respawn_offers: Array = []
	for row in authored:
		var rshape := _norm(row)
		if int(rshape["kind"]) == 2:
			respawn_targets.append(str(rshape["sink_id"]))
			respawn_offers.append(str(rshape["offer_id"]))
	_check(respawn_targets == ["item_soulbind_ticket", "item_soulbind_ticket"]
			and respawn_offers == ["respawn_soulbind_ticket", "respawn_soulbind_eight"]
			and ResourceLoader.exists(SOULBIND_ITEM_PATH),
		"both respawn rows grant the real item_soulbind_ticket item under distinct offer ids")
	# The open design call, REPORTED and not asserted (#186).
	print("[report] priced mounts by their own source: %d DROP, %d VENDOR (the catalog's copy said VENDOR only)" % [
		mounts_drop, mounts_vendor])

	# The schema's kind vocabulary is the panel's labels.
	_check(Catalog.kind_name(Catalog.SinkKind.MOUNT) == "mount"
		and Catalog.kind_name(Catalog.SinkKind.TITLE) == "title"
		and Catalog.kind_name(Catalog.SinkKind.RESPAWN) == "respawn"
		and Catalog.kind_name(99) == "", "kind_name names the three legs and nothing else")

	# --- the record's lookups ----------------------------------------------
	var looked_up: int = 0
	for row in authored:
		var offer_id := str(_norm(row)["offer_id"])
		if record.get_sink(offer_id) == row:
			looked_up += 1
	_check(looked_up == authored.size(),
		"get_sink returns the authored row for every sink id (%d/%d)" % [looked_up, authored.size()])
	_check(record.get_sink("") == {}, "get_sink(\"\") is {} rather than a row")
	_check(record.get_sink("mount_ghost_x") == {}, "get_sink of an unknown id is {}")
	var copy: Array = record.rows()
	if not copy.is_empty():
		copy[0]["sigils"] = -1
	_check(int(record.sinks[0].get("sigils")) > 0, "rows() hands out a copy, not the live catalog")

	# --- 3a. the validator names every malformation ------------------------
	var blank = Catalog.new()
	_check(not blank.is_valid(), "an empty record is invalid")
	_check(blank.validate().has("no sink rows"), "an empty record refuses by name ('no sink rows')")

	var dup = record.duplicate(true)
	dup.sinks.append(_norm(authored[0]))
	dup.sinks[dup.sinks.size() - 1]["quantity"] = 1
	var dup_problems: Array = dup.validate()
	var dupe_named: bool = false
	for problem in dup_problems:
		if str(problem).contains("duplicate offer_id"):
			dupe_named = true
	_check(not dup.is_valid() and dupe_named, "a duplicate offer id refuses by name")

	var free = record.duplicate(true)
	free.sinks[0]["sigils"] = 0
	_check(not free.is_valid() and str(free.validate()).contains("no positive price"),
		"a zero price refuses by name")
	free.sinks[0]["sigils"] = -25
	_check(not free.is_valid() and str(free.validate()).contains("no positive price"),
		"a negative price refuses by name")

	var legless = record.duplicate(true)
	legless.sinks[0]["kind"] = 7
	_check(not legless.is_valid() and str(legless.validate()).contains("has no grant leg"),
		"a kind with no grant leg refuses by name (no fake sinks)")

	var mute = record.duplicate(true)
	mute.sinks[0]["display_name"] = ""
	_check(not mute.is_valid() and str(mute.validate()).contains("no display name"),
		"a row with no display name refuses by name")

	var empty_grant = record.duplicate(true)
	empty_grant.sinks[0]["quantity"] = 0
	_check(not empty_grant.is_valid() and str(empty_grant.validate()).contains("grants no quantity"),
		"a row that grants nothing refuses by name")

	var not_a_row = Catalog.new()
	not_a_row.sinks = ["mount_meadow_pacer"]
	_check(not not_a_row.is_valid() and str(not_a_row.validate()).contains("not a Dictionary"),
		"a row that is not a Dictionary refuses by name")

	# --- 3b. install-on-success only, and null is refused -------------------
	_check(not Catalog.install(null), "install(null) is refused")
	_check(Catalog.install(record), "the authored record installs")
	_check(Catalog.current() == record, "the installed record is the one read back")
	_check(not Catalog.install(dup), "a malformed record is refused")
	_check(Catalog.current() == record, "a refused install leaves the previous record in force")

	# A script-mode reader resolves the authored path when nothing installed it.
	Catalog._current = null
	Catalog._resolved = false
	var statically = Catalog.current()
	_check(statically != null and statically.sinks.size() == FORMER_ROWS.size(),
		"a script-mode reader resolves the authored record from its path")
	Catalog.install(record)

	# --- 3c. the service refuses the ACTION, not just the row --------------
	var SinkService = load(SinkServicePath)
	_check(SinkService != null, "the sink service script loads")
	if SinkService == null:
		_finish()
		return
	var svc = SinkService.singleton()
	_check(svc != null, "the sink service singleton is reachable")

	var catalog_rows: Array = svc.get_catalog("")
	_check(catalog_rows.size() == FORMER_ROWS.size(),
		"the service prices the authored catalog (%d rows)" % catalog_rows.size())
	var wallet_free: int = 0
	for row in catalog_rows:
		var offer_id := str(row.get("offer_id", row.get("sink_id", "")))
		var authored_row = record.get_sink(offer_id)
		if not authored_row.is_empty() \
			and int(row.get("sigils", -1)) == int(authored_row.get("sigils", -2)) \
			and str(row.get("display_name", "")) == str(authored_row.get("display_name", "")) \
			and not str(row.get("kind_name", "")).is_empty():
			wallet_free += 1
	_check(wallet_free == FORMER_ROWS.size(),
		"every catalog row reads its price, name and kind off the record (%d/%d)" % [
			wallet_free, FORMER_ROWS.size()])

	var kept = Catalog.current()
	Catalog._current = null
	Catalog._resolved = true
	_check(svc.get_catalog("").is_empty(), "with no record the service prices nothing")
	_check(svc.get_sink("mount_meadow_pacer").is_empty(), "with no record no sink row resolves")
	var refused: Dictionary = svc.buy_sink("sink_probe_missing", "mount_meadow_pacer")
	_check(not bool(refused.get("success", true)) and str(refused.get("reason", "")).contains("no sink catalog record"),
		"with no record the purchase is refused by name ('no sink catalog record'), not priced from code")
	Catalog.install(kept)
	_check(not svc.get_catalog("").is_empty(), "the record comes back after the refusal leg")

	_finish()


func _finish() -> void:
	print("SigilSinks: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
