## BoutHostService - the S12 keystone: the RUNTIME that hosts a bout.
##
## Everything before this service is verified parts (lobby, rooms,
## bridge, teleports) with no production assembly. This service IS the
## assembly: on LobbyService.bout_assembled it spawns the arena room,
## seats every participant as a LINKED fighter (owner clarifier:
## players use their own class/gear/build -- no duel-set loaner forms;
## the seat binds the live entity by entity_id), arms the start timer
## against the zone's entry deadline, and on bout_ended pays out and
## tears the room down.
##
## The loop after tonight: stone -> queue -> assemble -> HOSTED ROOM
## -> fight -> payout -> home.
##
## Trial bout (the retention keystone): on LobbyService's
## trial_fallback_due, the host fabricates the marshal's dummies and
## hosts a winnable 1 v N lesson. Reduced payout; QuestService
## (KILL "marshal's dummies") and AchievementService (bout_win)
## credit on the win. Empty-queue hour: queue-of-one still means a
## fight, and the first stone touch ends in one.
##
## Payout (first pass, honest bookkeeping): winners take XP + gold,
## losers take consolation XP, via PlayerManager's duck-typed
## progression surface. Depth (per-kill credit, titles, wagers) is
## parked in labs/prd-bout-host.md.
##
## Host book shape: instance_id -> {zone_id, room, participants,
## started}. The bout_ended connection binds the instance_id (signal
## arity stays 2; the book key rides the bind).
extends Node

# The arena instance script is loaded when a room is actually hosted or a
# trial opens (T097), not with the autoload compile.
const ARENA_SCENE_PATH := "res://scenes/instances/arena_instance.gd"
const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind
const Contract = preload("res://core/schemas/instance_contract.gd")

## Payout values are data: data/balance/bout_rewards.tres. The service
## owns the win/loss gates and the ledger; the record owns the amounts.
## Dummy display name (QuestService KILL objectives target display
## names -- the lint's credit rule, same as "Wolf" for wolves).
const TRIAL_DUMMY_NAME: String = "marshal's dummies"
const TRIAL_DUMMY_COUNT: int = 2

# instance_id -> {zone_id, room, participants: Array, started: bool}
var _hosted: Dictionary = {}
# Trial id uniquifier (two trials can be born in the same second).
var _trial_seq: int = 0

const DATA_ID := "bout_rewards"
var _rewards_cache: BoutRewardsData = null

## The ranked ladder (data/balance/bout_ratings.tres). The service owns the
## gates and the ledger; the record owns the numbers.
const BoutRatingData = preload("res://core/schemas/bout_rating_data.gd")
const RATING_KV_PREFIX: String = "bout_rating:"
var _ratings_cache: BoutRatingData = null
## player_id -> rating. Read lazily through the store, so a restart keeps the
## ladder instead of starting everyone over.
var _ratings: Dictionary = {}
## The last rated bout's result (the door's own read path: a probe, a test, and
## the room board's standings refresh read the same shape).
var _last_rating: Dictionary = {}

## Resolve the payout record through DataService. The service owns the
## gates; the record owns the amounts.
func _rewards_data() -> BoutRewardsData:
	if _rewards_cache != null and _rewards_cache.is_valid():
		return _rewards_cache
	var ds = _data_service()
	if ds == null or not ds.has_method("get_bout_rewards"):
		return null
	_rewards_cache = ds.get_bout_rewards()
	if _rewards_cache == null or not _rewards_cache.is_valid():
		GameLog.warn("BoutHostService: reward record %s is missing or invalid" % DATA_ID)
		return null
	return _rewards_cache


func _ready() -> void:
	if LobbyService != null and LobbyService.has_signal("bout_assembled"):
		LobbyService.bout_assembled.connect(_on_bout_assembled)
		GameLog.info("BoutHostService: armed on bout_assembled")
	if LobbyService != null and LobbyService.has_signal("trial_fallback_due"):
		LobbyService.trial_fallback_due.connect(_on_trial_fallback_due)
		GameLog.info("BoutHostService: armed on trial_fallback_due (the marshal watches)")
	# A player who leaves the world mid-bout is a real departure, not just an
	# AFK kick. Drop their level from the room's reference book and retune the
	# survivors; otherwise a departed level 60 keeps everyone normalized around
	# a fighter who is no longer in the room.
	if EntityService != null and EntityService.has_signal("player_left"):
		EntityService.player_left.connect(_on_player_left)


func _on_player_left(player, _metadata = null) -> void:
	if player == null or _hosted.is_empty():
		return
	var pid: String = ""
	if "entity_id" in player:
		pid = str(player.entity_id)
	elif player.has_method("get_entity_id"):
		pid = str(player.get_entity_id())
	if pid == "":
		return
	for instance_id in _hosted.keys():
		var book: Dictionary = _hosted[instance_id]
		var room = book.get("room")
		if room == null or room.is_over():
			continue
		if not room.has_fighter(pid):
			continue
		room.remove_fighter(pid)
		var participants: Array = book.get("participants", [])
		participants.erase(pid)
		GameLog.info("BoutHostService: %s left bout %s; reference retuned" % [pid, instance_id])


## The marshal's trial bout: fabricate the dummy block, host a real
## room around it. Dummies are entity-free (bridge bypasses them);
## the queued player gets a winnable fight that teaches the mode.
func _on_trial_fallback_due(zone_id: String, block: Dictionary) -> void:
	var pids: Array = block.get("player_ids", [])
	if pids.is_empty():
		return
	var zone = _zone(zone_id)
	if zone == null:
		GameLog.warn("BoutHostService: trial for unknown zone %s dropped" % zone_id)
		return
	_trial_seq += 1
	var instance_id: String = "trial_%s_%d_%d" % [zone_id, int(Time.get_unix_time_from_system()), _trial_seq]
	var arena_script: Script = load(ARENA_SCENE_PATH)
	if arena_script == null:
		return
	var room = arena_script.new()
	room.zone_data = zone
	room.instance_id = instance_id
	room._trial = true
	get_tree().root.add_child(room)

	var participants: Array = []
	# The queuer keeps their real identity, level book, and stone --
	# the aged block CARRIES the origin stone they queued at.
	var solo_stones: Dictionary = {}
	var queued_stone = block.get("origin_stone", Vector3.ZERO)
	for i in range(pids.size()):
		if queued_stone != Vector3.ZERO:
			room.origin_stones[str(pids[i])] = queued_stone
		_seat(room, str(pids[i]), 0, zone, participants)
		solo_stones[str(pids[i])] = room.origin_stones.get(str(pids[i]), Vector3.ZERO)
	# The marshal's dummies: entity-free, trial-tuned, team 1.
	for d in range(TRIAL_DUMMY_COUNT):
		room.spawn_dummy_fighter("trial_dummy_%d" % d, 1)

	_hosted[instance_id] = {
		"zone_id": zone_id,
		"room": room,
		"participants": participants,
		"started": false,
		"trial": true,
	}
	if room.has_signal("bout_ended"):
		room.bout_ended.connect(_on_bout_ended.bind(instance_id))

	# Trial bouts start fast -- the lesson should not make anyone wait
	# out a lobby deadline.
	room.start_deadline_override = 4.0
	var timer := get_tree().create_timer(4.0)
	timer.timeout.connect(func(): _start_if_live(instance_id))

	# Inbound teleport: the queuer is already standing at the stone;
	# stage them into the trial via the standard assembly path.
	LobbyService.bout_assembled.emit(zone_id, instance_id, participants, [], solo_stones)
	for pid in participants:
		_toast(str(pid), "The marshal nods. A trial bout begins -- show them what you carry.", "trial_start:%s:%s" % [str(pid), instance_id])


## The rating record through DataService. A missing or malformed record refuses
## to rate -- there is no second ladder in code.
func _rating_data() -> BoutRatingData:
	if _ratings_cache != null and _ratings_cache.is_valid():
		return _ratings_cache
	var ds = _data_service()
	if ds == null or not ds.has_method("get_bout_ratings"):
		return null
	_ratings_cache = ds.get_bout_ratings()
	return _ratings_cache


## Host a bout: room + linked seats + start timer. This is the ONE door that
## builds an ArenaInstance. `_on_bout_assembled` is the lobby's call; a DIRECT
## join (the Rooms board's Join) has no assembly, and a room that is never
## hosted is a room nobody can stand in. The `_hosted` guard answers true for an
## instance that already has a room, so a second caller joins the live room
## instead of building a second one over the same floor.
func host_room(zone_id: String, instance_id: String, team_a: Array, team_b: Array,
		stones: Dictionary = {}) -> bool:
	if _hosted.has(instance_id):
		return true
	var zone = _zone(zone_id)
	if zone == null:
		GameLog.warn("BoutHostService: unknown zone %s; assembly dropped" % zone_id)
		return false
	var arena_script: Script = load(ARENA_SCENE_PATH)
	if arena_script == null:
		return false
	var room = arena_script.new()
	room.zone_data = zone
	room.instance_id = instance_id
	# Room registers itself with ArenaRoomService on tree entry.
	get_tree().root.add_child(room)
	# Origin stones ride the assembly signal (the round-trip
	# addresses); the seat path below only fills absences, so players
	# who queued through LobbyUI (no stone) fall back to bind point.
	for fid in stones:
		room.origin_stones[str(fid)] = stones[fid]

	var participants: Array = []
	for i in range(team_a.size()):
		_seat(room, str(team_a[i]), 0, zone, participants)
	for i in range(team_b.size()):
		_seat(room, str(team_b[i]), 1, zone, participants)

	_hosted[instance_id] = {
		"zone_id": zone_id,
		"room": room,
		"participants": participants,
		"started": false,
	}
	if room.has_signal("bout_ended"):
		room.bout_ended.connect(_on_bout_ended.bind(instance_id))

	# Start after the zone's entry deadline (contract default 20 s).
	# Probe/tool seam: the room may cap the deadline (script-mode
	# tests cannot wait the real 60-90 s).
	var deadline: float = 2.0
	if zone != null and "instance_entry_deadline" in zone:
		deadline = maxf(float(zone.instance_entry_deadline), 2.0)
	if "start_deadline_override" in room and float(room.start_deadline_override) >= 0.0:
		deadline = minf(deadline, float(room.start_deadline_override))
	var timer := get_tree().create_timer(deadline)
	timer.timeout.connect(func(): _start_if_live(instance_id))
	return true


## The lobby's assembly call: the same door, nothing added.
func _on_bout_assembled(zone_id: String, instance_id: String, team_a: Array,
		team_b: Array, stones: Dictionary = {}) -> void:
	host_room(zone_id, instance_id, team_a, team_b, stones)


## Close a hosted room early: the last body left before the bout began. The
## room NODE is freed so no floor and walls are left standing over the world,
## and the book is dropped so a later assembly hosts a fresh room. A closed or
## unknown bout answers false (nothing was open to close).
func close_room(instance_id: String) -> bool:
	var book: Dictionary = _hosted.get(instance_id, {})
	if book.is_empty():
		return false
	_hosted.erase(instance_id)
	var room = book.get("room")
	if room != null and is_instance_valid(room):
		room.queue_free()
	GameLog.info("BoutHostService: bout %s closed with no fighters left" % instance_id)
	return true


## Seat one linked fighter. Owner clarifier: the seat IS the player --
## no loaner loadout. Missing nodes still get seats (headless flow:
## the book exists; the scene swap owns bodies later).
func _seat(room, pid: String, team: int, zone, participants: Array) -> void:
	if room.has_fighter(pid):
		return
	room.spawn_fighter(pid, team)
	var level: int = 1
	var entity = _entity(pid)
	if entity != null and "level" in entity:
		level = int(entity.level)
	room.set_fighter_level(pid, level)
	var stone: Vector3 = room.origin_stones.get(pid, Vector3.ZERO)
	if stone == Vector3.ZERO:
		stone = _stone_for(pid, zone)
		room.origin_stones[pid] = stone
	participants.append(pid)


## Origin stone fallback: the zone's bind point (players who arrived
## through the LobbyUI queue rather than a stone still go home).
func _stone_for(pid: String, zone) -> Vector3:
	if zone != null and "bind_point" in zone:
		return zone.bind_point
	return Vector3.ZERO


func _start_if_live(instance_id: String) -> void:
	var book: Dictionary = _hosted.get(instance_id, {})
	if book.is_empty():
		return
	var room = book.get("room")
	if room == null or room.is_over() or room.is_started():
		return
	room.start_bout()
	book["started"] = true
	_announce_start(book, instance_id)


func _announce_start(book: Dictionary, instance_id: String) -> void:
	# One start line per mode. Elimination really is last-team-standing;
	# TDM is first-to-target; royale is the closing valley. The generic
	# line used to lie to TDM players.
	var copy := "The bout begins. Last team standing."
	var room = book.get("room")
	if room != null and room.has_method("bout_rules"):
		var rules: Dictionary = room.bout_rules()
		var mode: int = int(rules.get("mode", -1))
		if mode == Contract.InstanceMode.TEAM_DEATHMATCH:
			copy = "The bout begins. First to %d kills." % int(rules.get("kill_target", 20))
		elif mode == Contract.InstanceMode.ROYALE:
			copy = "The bout begins. The valley closes."
	for pid in book.get("participants", []):
		_toast(str(pid), copy, "bout_start:%s:%s" % [str(pid), instance_id])


## Bout closed: payout, release, teardown. instance_id arrives via
## the connect-time bind (signal args first, bound args after).
## winner_team -1 = DRAW (the clock ran out -- owner point 1: squatting
## pays nobody; everyone takes consolation XP so the queue is the loop).
func _on_bout_ended(winner_team: int, stats: Dictionary, instance_id: String) -> void:
	var book: Dictionary = _hosted.get(instance_id, {})
	if book.is_empty():
		return
	_hosted.erase(instance_id)
	var mode: int = _book_mode(book)
	if mode == Contract.InstanceMode.ROYALE:
		_pay_royale(winner_team, stats, book)
		_credit_streak_achievements(book)
	elif winner_team >= 0:
		_pay_out(winner_team, book)
		_credit_streak_achievements(book)
	else:
		_pay_draw(book)
	# The ladder reads the SAME book the payout just read: one result, one room,
	# one announcement.
	_announce_ratings(_rate_bout(winner_team, book))
	_record_recent(winner_team, book, instance_id)
	var room = book.get("room")
	if room != null:
		room.queue_free()
	GameLog.info("BoutHostService: bout %s closed (winner team %d)" % [instance_id, winner_team])


## The bout's mode from the room's own rules (draws never misroute).
func _book_mode(book: Dictionary) -> int:
	var room = book.get("room")
	if room != null and room.bout_rules() != null:
		return int(room.bout_rules().get("mode", -1))
	return -1


## ---- ROYALE ledger -------------------------------------------------------

## Placement payout (owner answers): Last Light takes the crown purse
## + survival XP + kill credit + the first-win marker; everyone else
## takes survival XP + kill credit + consolation. Kills come from the
## room's streak book (each booked death credits one killer). The fog
## itself never pays a kill; the last standing team took the credit
## in-world already.
func _pay_royale(winner_team: int, stats: Dictionary, book: Dictionary) -> void:
	var room = book.get("room")
	if room == null:
		return
	var rewards := _rewards_data()
	if rewards == null:
		GameLog.error("BoutHostService: royale payout refused - reward record missing")
		return
	var ach = _achievement_service()
	var elapsed: float = float(stats.get("elapsed_seconds", 0.0))
	for pid in book.get("participants", []):
		var sid: String = str(pid)
		var f = room._fighters.get(sid)
		if f == null:
			continue
		var kills: int = int(room.kill_counts.get(sid, 0))
		var survival_xp: int = int(elapsed / 60.0) * rewards.royale_survival_xp_per_min
		if ach != null:
			ach.track(sid, "royale_survival", 1)
			if kills >= 5:
				ach.track(sid, "royale_kill", kills)
		if int(f.team) == winner_team:
			var first: bool = _grant_last_light(sid, ach)
			var xp: int = rewards.royale_win_xp + survival_xp + kills * rewards.royale_kill_xp \
				+ (rewards.royale_first_win_xp if first else 0)
			_grant(sid, xp, rewards.royale_win_gold)
			var crown: String = " LAST LIGHT. The valley remembers." if first \
				else " Last Light. The valley empties."
			_toast(sid, "You are the%s (+%d XP, +%d gold)" % [crown, xp, rewards.royale_win_gold], "royale_win:%s" % sid)
		else:
			var xp2: int = rewards.royale_consolation_xp + survival_xp + kills * rewards.royale_kill_xp
			_grant(sid, xp2, 0)
			_toast(sid, "The fog takes you. You survived %.0f s. (+%d XP)" % [elapsed, xp2], "royale_out:%s" % sid)


## First Last Light ever: tracks the royale_win category (the
## royale_first_win achievement unlocks at 1 and carries
## title_reward = title_last_light) and reports whether this call
## was the player's first.
func _grant_last_light(player_id: String, ach) -> bool:
	if ach == null:
		return false
	var first := true
	if ach.has_method("get_unlocked_achievements"):
		first = not ("royale_first_win" in ach.get_unlocked_achievements(player_id))
	ach.track(player_id, "royale_win", 1)
	return first


## Consolation for everyone on a draw -- never zero, never a win.
func _pay_draw(book: Dictionary) -> void:
	var room = book.get("room")
	if room == null:
		return
	var rewards := _rewards_data()
	if rewards == null:
		GameLog.error("BoutHostService: draw payout refused - reward record missing")
		return
	for pid in book.get("participants", []):
		var sid: String = str(pid)
		if room._fighters.has(sid):
			_grant(sid, rewards.consolation_xp, 0)
			_toast(sid, "The clock ran out. A draw -- the marshal pays the lesson. (+%d XP)" % rewards.consolation_xp, "bout_draw:%s" % sid)


## ---- THE RANKED LADDER ---------------------------------------------------
##
## A bout paid XP and gold and left no standing behind: a winner could fight
## all night and wake at the same rating as a stranger. The rating is a
## per-player Elo number on the authored curve, written through the same
## DictStore the waypoints use, so it survives a restart.
##
## What this section does NOT do, on purpose (each refusal NAMES its reason and
## writes nothing):
##   - a TRIAL bout rates nobody (a lesson against the marshal's dummies is not
##     a contest between players);
##   - a bout that never STARTED rates nobody (an aborted room is not a result);
##   - a DRAW moves neither rating (the clock is not evidence of skill);
##   - one fighter cannot be rated (a contest needs two sides).


## A player's live rating. A body with no record starts at the authored value;
## a stored value is read back once and kept, so the ladder survives a restart.
func rating_for(player_id: String) -> int:
	var bal := _rating_data()
	if player_id == "":
		return 0 if bal == null else bal.starting_rating
	if _ratings.has(player_id):
		return int(_ratings[player_id])
	var value: int = 1200 if bal == null else bal.starting_rating
	var stored = _stored_rating(player_id)
	if stored != null:
		value = int(stored)
		if bal != null:
			value = bal.clamp_rating(value)
	_ratings[player_id] = value
	return value


## The admin/season seam: set one rating, clamped by the record, and persist it.
## Refuses a missing record by name (there is no ladder to clamp against).
func set_rating(player_id: String, value: int) -> bool:
	if player_id == "":
		return false
	var bal := _rating_data()
	if bal == null:
		GameLog.warn("BoutHostService: rating write refused for %s - the rating record is missing" % player_id)
		return false
	_ratings[player_id] = bal.clamp_rating(value)
	_store_rating(player_id, int(_ratings[player_id]))
	return true


## Forget one fighter's record (a season reset, and a gate's cleanup).
func reset_rating(player_id: String) -> void:
	_ratings.erase(player_id)
	DictStore.new().erase(RATING_KV_PREFIX + player_id)


## The stands, highest first. `limit` <= 0 answers every known fighter.
func standings(limit: int = 5) -> Array:
	var rows: Array = []
	for pid in _ratings.keys():
		rows.append({"player_id": str(pid), "rating": int(_ratings[pid])})
	# A stored record nobody has met this session still belongs on the board.
	var bal := _rating_data()
	for key in DictStore.new().all_keys():
		var k: String = str(key)
		if not k.begins_with(RATING_KV_PREFIX):
			continue
		var other: String = k.substr(RATING_KV_PREFIX.length())
		if _ratings.has(other):
			continue
		var stored = _stored_rating(other)
		if stored == null:
			continue
		var value: int = int(stored)
		if bal != null:
			value = bal.clamp_rating(value)
		rows.append({"player_id": other, "rating": value})
	rows.sort_custom(func(a, b): return int(a["rating"]) > int(b["rating"]))
	if limit > 0 and rows.size() > limit:
		return rows.slice(0, limit)
	return rows


## The last rated bout, for a door or a gate to read without polling.
func last_rating_result() -> Dictionary:
	return _last_rating.duplicate(true)


func _stored_rating(player_id: String) -> Variant:
	var key: String = RATING_KV_PREFIX + player_id
	var got: Dictionary = DictStore.new().get_many([key])
	return got.get(key, null)


func _store_rating(player_id: String, value: int) -> void:
	DictStore.new().set_kv(RATING_KV_PREFIX + player_id, value)


## Rate one closed bout. Returns {ok, rated, reason, deltas, ratings, lines}.
func _rate_bout(winner_team: int, book: Dictionary) -> Dictionary:
	var out: Dictionary = {"ok": false, "rated": false, "reason": "",
		"deltas": {}, "ratings": {}, "lines": {}}
	_last_rating = out
	var bal := _rating_data()
	if bal == null:
		out["reason"] = "the rating record is missing, so the bout rates nobody"
		GameLog.warn("BoutHostService: " + str(out["reason"]))
		return out
	if bool(book.get("trial", false)):
		out["reason"] = "a trial bout is a lesson, not a rating"
		return out
	if not bool(book.get("started", false)):
		out["reason"] = "the bout never started, so it rates nobody"
		return out
	var room = book.get("room")
	if room == null:
		out["reason"] = "no room, so there is no result to rate"
		return out
	var pids: Array = []
	for pid in book.get("participants", []):
		pids.append(str(pid))
	if pids.size() < 2:
		out["reason"] = "one fighter cannot be rated"
		return out
	var teams: Dictionary = {}
	for pid in pids:
		var f = room._fighters.get(pid)
		if f == null:
			out["reason"] = "a fighter has no seat, so the result cannot be judged"
			return out
		teams[pid] = int(f.team)
	# SNAPSHOT first: every delta comes from the ratings the bout STARTED at, so
	# one write cannot feed the next fighter's curve.
	var before: Dictionary = {}
	for pid in pids:
		before[pid] = rating_for(pid)
	var deltas: Dictionary = {}
	var after: Dictionary = {}
	if winner_team < 0:
		# A DRAW is recorded and moves nothing.
		for pid in pids:
			deltas[pid] = 0
			after[pid] = int(before[pid])
	else:
		for pid in pids:
			var opp_sum: int = 0
			var opp_n: int = 0
			for other in pids:
				if int(teams[other]) != int(teams[pid]):
					opp_sum += int(before[other])
					opp_n += 1
			if opp_n <= 0:
				out["reason"] = "a fighter has no opponent, so the result cannot be judged"
				return out
			var opp_rating: int = int(round(float(opp_sum) / float(opp_n)))
			var won: bool = int(teams[pid]) == winner_team
			var moved: int = bal.delta(int(before[pid]), opp_rating, won)
			deltas[pid] = moved
			after[pid] = bal.clamp_rating(int(before[pid]) + moved)
	for pid in pids:
		_ratings[pid] = int(after[pid])
		_store_rating(pid, int(after[pid]))
	out["ok"] = true
	out["rated"] = true
	out["deltas"] = deltas
	out["ratings"] = after
	out["lines"] = _rating_lines(pids, deltas, after, winner_team < 0)
	_last_rating = out
	return out


## The words for one bout, per fighter. Every line names EVERY fighter's new
## rating, so "both players' new ratings" is one sentence a player can read.
func _rating_lines(pids: Array, deltas: Dictionary, after: Dictionary, is_draw: bool) -> Dictionary:
	var parts: Array = []
	for pid in pids:
		parts.append("%s %d (%s%d)" % [_rating_name(str(pid)), int(after[pid]),
			"+" if int(deltas[pid]) >= 0 else "", int(deltas[pid])])
	var head: String = "The clock ran out: no rating moves. " if is_draw else "Bout rated. "
	var line: String = head + ", ".join(parts) + "."
	var out: Dictionary = {}
	for pid in pids:
		out[str(pid)] = line
	return out


func _rating_name(player_id: String) -> String:
	var body = _entity(player_id)
	if body != null and is_instance_valid(body) and "display_name" in body \
			and str(body.display_name) != "":
		return str(body.display_name)
	return player_id


func _announce_ratings(result: Dictionary) -> void:
	if not bool(result.get("rated", false)):
		return
	var lines: Dictionary = result.get("lines", {})
	for pid in lines.keys():
		var line: String = str(lines[pid])
		_toast(str(pid), line, "bout_rating:%s:%d" % [str(pid), line.hash()])


## The rival book (owner point 4): every REAL bout (no trial, at
## least two participants) records a recent-players entry per fighter
## -- who else fought, where, the result. One-click Rematch reads
## this book. Privacy: is_recent_hidden fighters are not written
## into OTHERS' books; they still keep their own record.
func _record_recent(winner_team: int, book: Dictionary, _instance_id: String) -> void:
	var svc = _recent_service()
	if svc == null:
		return
	if bool(book.get("trial", false)):
		return
	var participants: Array = book.get("participants", [])
	if participants.size() < 2:
		return
	var room = book.get("room")
	if room == null:
		return
	var teams: Dictionary = {}
	for pid in participants:
		var f = room._fighters.get(str(pid))
		teams[str(pid)] = int(f.team) if f != null else -1
	for pid in participants:
		var sid: String = str(pid)
		svc.record_bout(participants, str(book.get("zone_id", "")), \
			int(room._rules.get("mode", 0)), winner_team, teams)


## Killstreak achievements (owner point 2): the templated kill_streak
## defs (3/5/10/25/50) get their missing tracker. One increment per
## fighter per bout at their BEST streak; the service caps progress
## at each def's target and _do_unlock guards repeats.
func _credit_streak_achievements(book: Dictionary) -> void:
	var room = book.get("room")
	if room == null:
		return
	var ach = _achievement_service()
	if ach == null:
		return
	for pid in book.get("participants", []):
		var sid: String = str(pid)
		var best: int = room.best_streak_for(sid)
		if best > 0:
			ach.track(sid, "kill_streak", best)


## Payout via the duck-typed progression surface. Never throws on
## missing ledgers (headless/probe flow has no PlayerManager book).
func _pay_out(winner_team: int, book: Dictionary) -> void:
	var room = book.get("room")
	if room == null:
		return
	var rewards := _rewards_data()
	if rewards == null:
		GameLog.error("BoutHostService: bout payout refused - reward record missing")
		return
	var trial: bool = bool(book.get("trial", false))
	for pid in book.get("participants", []):
		var sid: String = str(pid)
		var f = room._fighters.get(sid)
		if f == null:
			continue
		if int(f.team) == winner_team:
			if trial:
				_grant(sid, rewards.trial_win_xp, rewards.trial_win_gold)
				_toast(sid, "The marshal is satisfied. (+%d XP, +%d gold)" % [rewards.trial_win_xp, rewards.trial_win_gold], "trial_win:%s" % sid)
				_credit_trial_win(sid)
			else:
				_grant(sid, rewards.win_xp, rewards.win_gold)
				_toast(sid, "Victory. The marshal's purse opens. (+%d XP, +%d gold)" % [rewards.win_xp, rewards.win_gold], "bout_win:%s" % sid)
		else:
			var xp: int = rewards.trial_loss_xp if trial else rewards.consolation_xp
			_grant(sid, xp, 0)
			_toast(sid, "The bout is lost. The lesson is paid. (+%d XP)" % xp, "bout_lose:%s" % sid)


## Quest + achievement credit on a trial win. QuestService KILL
## objectives target the dummy display name; AchievementService
## tracks the bout_win category (data/achievements trial_by_fire).
func _credit_trial_win(player_id: String) -> void:
	var qs = _quest_service()
	if qs != null and qs.has_method("update_quest_progress"):
		qs.update_quest_progress(player_id, 0, TRIAL_DUMMY_NAME, 1)
	var ach = _achievement_service()
	if ach != null:
		ach.track(player_id, "bout_win", 1)


func _grant(pid: String, xp: int, gold: int) -> void:
	var pm = _player_manager()
	if pm == null:
		return
	if pm.has_method("add_experience"):
		pm.add_experience(xp)
	if gold > 0 and pm.has_method("add_gold"):
		pm.add_gold(gold)


# ---- Inspection surface (probe) ------------------------------------------

func hosted_bout_ids() -> Array:
	return _hosted.keys()


func is_hosting(instance_id: String) -> bool:
	return _hosted.has(instance_id)


# ---- Resolvers ------------------------------------------------------------

func _zone(zone_id: String):
	if ZoneManager == null:
		return null
	return ZoneManager.get_zone(zone_id)


func _entity(pid: String):
	if EntityService == null:
		return null
	return EntityService.get_entity(pid)


func _player_manager():
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return null
	return (ml as SceneTree).root.get_node_or_null("PlayerManager")


func _data_service():
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return null
	return (ml as SceneTree).root.get_node_or_null("DataService")


func _toast(player_id: String, message: String, dedupe_key: String) -> void:
	var notif = _notification_service()
	if notif == null:
		return
	notif.notify(
		NotifKind.ZONE_CHANGED,
		message,
		"BoutHostService",
		dedupe_key,
		{},
		player_id)


func _notification_service():
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return null
	return (ml as SceneTree).root.get_node_or_null("NotificationService")


func _quest_service():
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return null
	return (ml as SceneTree).root.get_node_or_null("QuestService")


func _achievement_service():
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return null
	return (ml as SceneTree).root.get_node_or_null("AchievementService")


func _recent_service():
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return null
	return (ml as SceneTree).root.get_node_or_null("RecentPlayersService")
