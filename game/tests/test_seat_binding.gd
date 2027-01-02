## test_seat_binding.gd - the host SEATS the body it holds for a joined peer,
## through the world's own body door, with no probe table.
##
## Run: sh ./scripts/godot_test_runner.sh test_seat_binding -j 1
##
## Round 30 added `NetSession.bind_seat_body`, but nothing in production called
## it: a real host still refused every joined cast `actor-not-live` because the
## only body it holds for a peer is created by the world's body door, which
## knew nothing about the session. Round 31 closes that wiring here:
##   - `AgentBodyService.spawn` (the ONE door a non-human player body arrives
##     through) seats the body it just registered, matching the body's own
##     `entity_id` against the claims the host heard at handshake -- production
##     never has to know a peer id;
##   - a body no connected peer claimed is refused BY NAME instead of being
##     seated as somebody's caster;
##   - a joined cast resolves its caster through that seat and lands on the
##     host's own target with NO probe entry for the caster (only the enemy
##     target is a probe, as in test_cast_authority);
##   - despawn releases the seat (the next cast refuses `actor-not-live`), a
##     respawn re-seats the NEW body (a different node) and the next cast lands
##     on it, and a departed peer takes its seat with it.
##
## One fixture law this test learned the hard way (round 84): the shared cast
## door measures REACH between the REAL caster and the REAL target
## (`Skill.cast_refusal`, round 70's one law). The judge only reads the claim in
## the packet, so a target parked at the world origin while the seated body
## spawns on the globe surface is accepted by the judge and then honestly
## declined by the door -- `applied: 0`, "Out of range". That is the door
## working, not the seat failing, so this fixture puts the wolf at the seated
## body's feet and pins the out-of-reach case as its own leg.
##
## A second fixture law (T093): a spawn is NOT a seat yet. `AgentBodyService.spawn`
## lifts the body 1.6 m above the human and the seat law walks it onto the
## surface over ~100 physics frames (measured: it is still climbing at frame
## 99, and the human itself drifts ~3 m in the meantime). Three
## `await process_frame` waits are NOT a wait for that: a fast host runs zero
## physics steps in three frames (the body never moves and the mark passes),
## while a loaded runner can run the 1.6 m seat snap between the last
## `_mark_at_feet` and the reach assertion, leaving the mark ~2-3 m off the
## body ("Out of range"). The fixture now waits on PHYSICS frames until the
## body is on its seat (`_settle_body`: glued to the walk surface and no longer
## in the spawn snap), then marks, then asserts; the handshake and
## peer-departure waits are state-driven wall budgets, not frame counts.
##
## "Still for N frames" is NOT the seat law: a spawned body can land on a slope
## and slide downhill at 1-2 cm per physics frame for a long time (measured
## here: 1.9 m over 99 frames). Asking for five near-zero frames made the
## respawn leg red on the CI g1 runner (PR #385, attempt 1: "the respawned body
## settles on its seat before the mark is placed", 196 passed, 1 failed). The
## fixture now accepts a slow slide: the mark, the reach assert and the cast
## all happen in one physics frame, so a body that keeps sliding stays in reach.
##
## A third fixture law (T094 CI triage): the shared hit table rolls a MISS for
## `1 - hit_chance`. The seated guest body carries hit_chance 0.9725 against a
## level-1 mark (hit_base 0.95 + 0.0225 haste; probed: 113 misses in 4,000
## rolls), so any one of the three damage casts whiffed in ~1 run of 36
## (CI g1: "the seat alone resolved the caster (464 -> 464)" -- the verdict was
## accepted and the hit table rolled a miss). The fixture pins the attacker's
## hit_rating on the body and on its respawn, so the casts land and a red leg
## means the seat failed.
##
## The harness is the live globe (the real player body + walk law) plus two
## sessions in ONE process on loopback. What this does NOT hold: two machines,
## or a world that replaces a body without going through AgentBodyService.
extends SceneTree

const PORT: int = 18166
const SECRET: String = "seatwire"
const HOST_ID: String = "seatwire_host"
const GUEST: String = "agent_seatwire_guest"
const WOLF: String = "seatwire_wolf"
const HANDLE: String = "seatwire_rook"
const HEALTH: int = 500
const RECORD: String = "res://data/balance/intent_bounds.tres"
## A monster skill: no required class, no mana, 2.2 m reach (inside the melee
## line-of-sight exemption), so the body the host seats can actually cast it.
const BITE: String = "res://data/skills/monster/monster_bite.tres"
## State-driven wall budgets (ms) for the handshake and the peer departure.
const HANDSHAKE_MS: int = 15000
const LEAVE_MS: int = 5000
## A spawned body is seated once it is glued to the walk surface for
## SETTLE_GLUED_FRAMES consecutive PHYSICS frames and the last frame moved less
## than SETTLE_STEP_M (the spawn snap moves up to ~1.8 m in one frame); the cap
## bounds the wait. Sliding downhill is fine (see _settle_body).
const SETTLE_GLUED_FRAMES: int = 2
const SETTLE_STEP_M: float = 0.1
const SETTLE_MAX_FRAMES: int = 360

const SkillScript = preload("res://core/combat/skill.gd")
const SkillIntentGate = preload("res://core/net/skill_intent_gate.gd")
const HostIntentResolver = preload("res://core/net/host_intent_resolver.gd")

var _pass: int = 0
var _fail: int = 0
var _boot = null
var _globe: Node = null
var _host: NetSession = null
var _client: NetSession = null
var _bodies: Node = null
var _cs: Node = null
var _wolf = null
var _guest_peer: int = 0
## Each intent must carry a non-decreasing tick: a repeated tick is refused
## `stale-tick` before the caster is ever resolved.
var _tick: int = 0
## Diagnostic of the last _settle_body call, printed in the settle assertion.
var _settle_note: String = ""


class Mark extends Node3D:
	var entity_id := WOLF
	var level := 1
	var team_id := 0
	# Negative defensive ratings: the measured number is the damage the shared
	# door applied, never a dodge.
	var stats := {"dodge_rating": -100000.0, "parry_rating": -100000.0, "block_rating": -100000.0}
	var health := HEALTH
	var max_health := HEALTH
	func take_damage(amount: int, _source = null, _damage_type: String = "physical", _crit: bool = false) -> void:
		health -= amount
	func heal(amount: int) -> void:
		health = min(max_health, health + amount)
	func is_alive() -> bool:
		return health > 0
	func apply_status_effect(_effect) -> void:
		pass


func _initialize() -> void:
	_boot_scene.call_deferred()


func _boot_scene() -> void:
	_boot = load("res://tests/support/globe_boot.gd")
	_globe = await _boot.boot(self, _boot.HERO_STAGE_M, "")
	if _globe == null:
		print("  FAIL: could not boot the globe")
		_fail += 1
		_finish()
		return
	current_scene = _globe
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== SEAT BINDING ===")
	var record = load(RECORD)
	_assert(record != null, "the intent bounds record loads")
	if record == null:
		_finish()
		return
	NetAuthority.install(record)
	_cs = root.get_node_or_null("CombatSystem")
	_bodies = root.get_node_or_null("AgentBodyService")
	_assert(_cs != null and _cs.has_method("apply_authoritative"),
		"CombatSystem carries the authority door")
	_assert(_bodies != null and _bodies.has_method("spawn"),
		"the world's body door (AgentBodyService) is mounted")
	if _cs == null or _bodies == null:
		_finish()
		return
	var schema = load(BITE)
	_assert(schema != null, "the bite record loads")
	if schema == null:
		_finish()
		return
	var skill: Skill = SkillScript.from_schema(schema)

	# --- A. a host and a joined guest --------------------------------------
	_host = NetSession.new()
	_host.agent_id = HOST_ID
	var hosted: Dictionary = _host.host(PORT, SECRET)
	_assert(bool(hosted.get("ok", false)),
		"a host binds %d (%s)" % [PORT, str(hosted.get("reason", ""))])
	if not bool(hosted.get("ok", false)):
		_finish()
		return
	_client = NetSession.new()
	_client.agent_id = GUEST
	var joined: Dictionary = _client.join("127.0.0.1", PORT, SECRET)
	_assert(bool(joined.get("ok", false)),
		"a guest reaches the host (%s)" % str(joined.get("reason", "")))
	_assert(_drive_until(func() -> bool: return bool(_client.status().get("joined", false)), HANDSHAKE_MS),
		"the guest's handshake completes")
	var peers: Array = _host.peer_ids()
	_guest_peer = int(peers[0]) if not peers.is_empty() else 0
	_assert(_guest_peer != 0, "the host's roster names the guest peer (%d)" % _guest_peer)
	if _guest_peer == 0:
		_finish()
		return
	# The live session this process owns is the HOST's (the production host
	# machine); the body door reads it through the gate every cast already uses.
	SkillIntentGate.install(_host)

	# The enemy the host damages is a probe (as in test_cast_authority). The
	# CASTER is never a probe: that is the whole point of this receipt.
	_wolf = Mark.new()
	_wolf.entity_id = WOLF
	root.add_child(_wolf)
	HostIntentResolver.install_bodies({WOLF: _wolf})
	await process_frame

	# --- B. a body nobody claimed is refused by name -----------------------
	var stranger := Mark.new()
	stranger.entity_id = "nobody_claims"
	root.add_child(stranger)
	var refused: Dictionary = _host.bind_seat_for_body(stranger)
	_assert(not bool(refused.get("ok", true)) and
		str(refused.get("reason", "")).contains("claims"),
		"a body no peer claimed is refused by name ('%s')" % str(refused.get("reason", "")))
	_assert(_host.seat_body_for_agent("nobody_claims") == null,
		"a refused body leaves no seat behind")

	# --- C. the production body door seats the peer's body -----------------
	var spawn: Dictionary = _bodies.spawn("seatwire_account", HANDLE, {"entity_id": GUEST})
	_assert(bool(spawn.get("ok", false)),
		"the world spawns the guest's body through its own door (%s)" % str(spawn.get("reason", "")))
	var body = _bodies.body_for(HANDLE)
	_assert(body != null and is_instance_valid(body), "a real player body exists for the guest")
	if body == null:
		_finish()
		return
	_pin_hit_rating(body)
	_assert(str(body.entity_id) == GUEST,
		"the body carries the id the guest claimed ('%s')" % str(body.entity_id))
	_assert(_host.seat_body_for_agent(GUEST) == body,
		"the spawn seated the body with NO manual bind")
	var seat_info: Dictionary = spawn.get("seat", {})
	_assert(bool(seat_info.get("ok", false)),
		"the spawn reports the seat it took ('%s')" % str(seat_info.get("reason", "")))
	_assert(int(seat_info.get("peer_id", 0)) == _guest_peer,
		"the seat names the peer that claimed the body (%d)" % int(seat_info.get("peer_id", 0)))

	# --- C2. the HOST judges REACH on the body it really holds ---------------
	# Round 84 measured the door declining a far cast while the judge said yes,
	# and the echo carried `applied 0`: a client could not tell a lie from a bug.
	# Round 85 makes the host ask the SAME reach law its door asks before it
	# executes, so a target out of the seated body's reach is a NAMED refusal.
	# The fixture then moves the wolf to the body's feet, so the seat itself is
	# what the next legs prove.
	var far_built: Dictionary = NetAuthority.intent_for_skill(skill, GUEST, WOLF, 1.0, _next_tick())
	var far_app: Dictionary = HostIntentResolver.apply(NetAuthority.declare_band(far_built.intent), _host)
	_assert(not bool(far_app.get("ok", true)),
		"the host REFUSES the far intent (%s)" % str(far_app.get("code", "")))
	_assert(str(far_app.get("code", "")) == HostIntentResolver.REFUSE_REACH_MISMATCH,
		"the far intent is refused reach-mismatch ('%s')" % str(far_app.get("code", "")))
	_assert(str(far_app.get("detail", "")).contains("Out of range"),
		"the refusal names the measured range ('%s')" % str(far_app.get("detail", "")))
	_assert(is_zero_approx(float(far_app.get("applied", -1.0))),
		"a refused intent applied nothing (applied %s)" % str(far_app.get("applied", "?")))
	_assert(_wolf.health == HEALTH,
		"an out-of-reach cast leaves the target untouched (%d)" % _wolf.health)
	# The session AGREES: the same intent is a named refusal on the wire now, not
	# an accepted claim whose echo happens to be 0.
	var far_verdict: Dictionary = _host.submit_intent(_guest_peer, far_built.intent)
	_assert(not bool(far_verdict.get("ok", true)),
		"the judge refuses the far claim by name (%s)" % str(far_verdict.get("code", "")))
	_assert(str(far_verdict.get("code", "")) == HostIntentResolver.REFUSE_REACH_MISMATCH,
		"the session's refusal carries the host's code ('%s') -- not an accepted `applied 0`" % str(far_verdict.get("code", "")))
	# The spawned body is NOT at its seat yet: it spawns 1.6 m above the human
	# and the seat law walks it onto the surface over ~100 physics frames. Wait
	# for THAT in physics frames until it is still -- the number of physics
	# steps inside a process frame depends on host load, so three
	# `await process_frame` waits are not a settle (T093). Then place the mark
	# after the settle and assert the fixture gap with the bite's own law.
	_assert(await _settle_body(body),
		"the spawned body settles on its seat before the mark is placed (%s)" % _settle_note)
	_mark_at_feet(body)
	await physics_frame
	_mark_at_feet(body)
	_assert(str(skill.reach_refusal(body, _wolf)) == "",
		"the fixture's mark stands inside the bite's reach (%s)" % str(skill.reach_refusal(body, _wolf)))

	# --- D. a joined cast resolves its caster through the seat -------------
	var built: Dictionary = NetAuthority.intent_for_skill(skill, GUEST, WOLF, 1.0, _next_tick())
	_assert(bool(built.get("ok", false)),
		"the cast derives an intent (%s)" % str(built.get("code", "")))
	var verdict: Dictionary = _host.submit_intent(_guest_peer, built.intent)
	_assert(bool(verdict.get("ok", false)),
		"the host accepts the joined cast (%s)" % str(verdict.get("reason", "")))
	_assert(_wolf.health < HEALTH,
		"the host's wolf lost health to the seated caster (%d of %d; verdict %s)" % [_wolf.health, HEALTH, str(verdict)])

	# --- D2. the SEAT alone resolves a caster the registry does not hold ----
	# Every other leg could be satisfied by EntityService's registry lookup;
	# removing the registration proves the seat is what answers.
	var es = root.get_node_or_null("EntityService")
	var held_meta = es.get_entity_metadata(GUEST) if es != null else null
	if es != null and es.has_method("unregister_entity"):
		es.unregister_entity(body, "seat_only_probe")
	_assert(es == null or es.get_entity(GUEST) == null,
		"the registry no longer holds the guest's body")
	var seat_only_before: int = _wolf.health
	var seat_only: Dictionary = NetAuthority.intent_for_skill(skill, GUEST, WOLF, 1.0, _next_tick())
	var seat_only_verdict: Dictionary = _host.submit_intent(_guest_peer, seat_only.intent)
	_assert(bool(seat_only_verdict.get("ok", false)),
		"the cast is accepted with only the seat to resolve it (%s)" % str(seat_only_verdict.get("reason", "")))
	_assert(_wolf.health < seat_only_before,
		"the seat alone resolved the caster (%d -> %d)" % [seat_only_before, _wolf.health])
	if es != null and es.has_method("register_entity"):
		es.register_entity(body, held_meta, GUEST)

	# --- E. despawn releases the seat; a stale cast refuses by name --------
	_bodies.despawn(HANDLE)
	_assert(_host.seat_body_for_agent(GUEST) == null,
		"despawn releases the peer's seat")
	var stale: Dictionary = NetAuthority.intent_for_skill(skill, GUEST, WOLF, 1.0, _next_tick())
	var stale_verdict: Dictionary = _host.submit_intent(_guest_peer, stale.intent)
	_assert(not bool(stale_verdict.get("ok", true)),
		"a cast after despawn is refused")
	_assert(str(stale_verdict.get("code", "")) == NetAuthority.REFUSE_ACTOR_NOT_LIVE,
		"the refusal is actor-not-live ('%s')" % str(stale_verdict.get("code", "")))

	# --- F. a respawn re-seats the NEW body and the next cast lands --------
	var respawn: Dictionary = _bodies.spawn("seatwire_account", HANDLE, {"entity_id": GUEST})
	_assert(bool(respawn.get("ok", false)), "the world re-spawns the body")
	var new_body = _bodies.body_for(HANDLE)
	_assert(new_body != null and is_instance_valid(new_body), "the respawned body is live")
	_pin_hit_rating(new_body)
	_assert(new_body != body, "the respawned body is a NEW node (the old one is gone)")
	_assert(_host.seat_body_for_agent(GUEST) == new_body,
		"the respawn re-seated the new body (not the freed one)")
	var before: int = _wolf.health
	# The respawned body is a new node at its own seat and walks to it the same
	# way (the human has drifted too): wait for the seat in PHYSICS frames,
	# then mark against the settled body.
	_assert(await _settle_body(new_body),
		"the respawned body settles on its seat before the mark is placed (%s)" % _settle_note)
	_mark_at_feet(new_body)
	await physics_frame
	_mark_at_feet(new_body)
	_assert(str(skill.reach_refusal(new_body, _wolf)) == "",
		"the fixture's mark stands inside the bite's reach after the respawn (%s)" % str(skill.reach_refusal(new_body, _wolf)))
	var again: Dictionary = NetAuthority.intent_for_skill(skill, GUEST, WOLF, 1.0, _next_tick())
	var again_verdict: Dictionary = _host.submit_intent(_guest_peer, again.intent)
	_assert(bool(again_verdict.get("ok", false)), "the cast after respawn is accepted")
	_assert(_wolf.health < before,
		"the cast after respawn landed (%d -> %d; verdict %s)" % [before, _wolf.health, str(again_verdict)])

	# --- G. the seat follows the body it holds, not a copied position ------
	var seat_before = _host.seat_body_for_agent(GUEST)
	new_body.position += Vector3(2.0, 0.0, 0.0)
	await process_frame
	_assert(_host.seat_body_for_agent(GUEST) == seat_before,
		"the seat still resolves the same live body after it moves")

	# --- H. a departed peer takes its seat with it -------------------------
	_client.close("test done")
	# Wait for the host to actually drop the peer (state), not for a fixed poll
	# count: a loaded runner can take more polls to process the disconnect.
	_assert(_drive_until(func() -> bool: return _host.seat_body_for_agent(GUEST) == null, LEAVE_MS),
		"a departed peer's seat is dropped")

	_bodies.despawn(HANDLE)
	HostIntentResolver.clear_bodies()
	SkillIntentGate.clear()
	_host.close("test done")
	_finish()


# --- driving helpers -------------------------------------------------------

## Wait on PHYSICS frames until `body` is on its seat: glued to the walk
## surface (`is_glued`, the snap's own equation) for SETTLE_GLUED_FRAMES
## consecutive frames AND the last frame moved less than SETTLE_STEP_M, so the
## spawn's single-frame snap (up to ~1.8 m) has happened. Returns false if the
## body is freed or the cap is reached; `_settle_note` carries the numbers for
## the assertion.
## NOT "still for N frames": a spawned body that lands on a slope slides
## downhill at 1-2 cm per physics frame for as long as the slope lasts (the
## respawned body here slid 1.9 m over 99 frames before it stopped), so the
## "still" law read red on the CI runner where the drifted human leaves the
## body on a long slope. Sliding is fine: the mark, the reach assert and the
## cast happen in one physics frame.
func _settle_body(body) -> bool:
	_settle_note = "no physics frame ran"
	if body == null or not is_instance_valid(body):
		_settle_note = "no live body"
		return false
	var last: Vector3 = body.global_position
	var on_seat: int = 0
	var max_step: float = 0.0
	var last_step: float = 0.0
	for i in range(SETTLE_MAX_FRAMES):
		await physics_frame
		if body == null or not is_instance_valid(body):
			_settle_note = "body freed at physics frame %d" % i
			return false
		var now: Vector3 = body.global_position
		last_step = now.distance_to(last)
		max_step = maxf(max_step, last_step)
		last = now
		var glued_now: bool = true
		if body.has_method("is_glued"):
			glued_now = bool(body.is_glued(0.5))
		if glued_now and last_step < SETTLE_STEP_M:
			on_seat += 1
			if on_seat >= SETTLE_GLUED_FRAMES:
				_settle_note = "on seat at physics frame %d, last step %.3f m, max step %.3f m" % [i + 1, last_step, max_step]
				return true
		else:
			on_seat = 0
	var live: bool = body != null and is_instance_valid(body)
	_settle_note = "after %d physics frames pos=%s glued=%s last_step=%.3f m max_step=%.3f m" % [
		SETTLE_MAX_FRAMES, str(body.global_position) if live else "freed",
		str(bool(body.is_glued(0.5))) if live and body.has_method("is_glued") else "n/a",
		last_step, max_step]
	return false

## Put the mark INSIDE the body's swing, after the body has settled (see the
## note in C2). Two writes, because one against a body that is still falling
## leaves the old gap. The mark goes in front along the body's OWN forward
## axis: a bite sweeps a cone, so a mark at the body's feet but behind it is in
## reach and still takes no hit (round 85 measured exactly that: the cast was
## accepted, the cooldown was spent, and `applied` was 0).
func _mark_at_feet(body) -> void:
	if body == null or _wolf == null or not is_instance_valid(_wolf):
		return
	var node := body as Node3D
	var forward: Vector3 = -node.global_transform.basis.z
	if forward.length_squared() < 0.000001:
		forward = Vector3(0.0, 0.0, -1.0)
	_wolf.global_position = node.global_position + forward.normalized() * 1.2

## Pin the attacker's hit_rating so the shared hit table cannot roll a MISS
## (see the third fixture law in the header). CombatMath.get_entity_ratings
## reads it off the body's own stats dictionary on every roll; the rating is
## divided by level * hit_rating_level_factor, so 100000 clamps hit_chance to
## 1.0 whatever the haste bonus is.
func _pin_hit_rating(body) -> void:
	if body == null or not ("stats" in body) or not (body.stats is Dictionary):
		return
	body.stats["hit_rating"] = 100000.0

func _next_tick() -> int:
	_tick += 1
	return _tick

func _accumulate(frames: int, delta: float) -> void:
	for i in range(frames):
		if _host != null:
			_host.poll(delta)
		if _client != null:
			_client.poll(delta)
		OS.delay_msec(1)


func _drive_until(cond: Callable, ms: int) -> bool:
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		_accumulate(1, 0.02)
		if cond.call():
			return true
	return bool(cond.call())


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % label)
	else:
		_fail += 1
		print("FAIL: %s" % label)


func _finish() -> void:
	print("TestSeatBinding: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)
