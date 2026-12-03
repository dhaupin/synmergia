## AgentRoster - the human<->agent pairing law (agent slots).
##
## The law this service holds (labs/prd-agent-play.md sec 12-13): every
## agent belongs to EXACTLY ONE human account, and every human account may
## run a bounded number of agents. An agent is a PLAYER-shaped body of its
## own -- agents never play a human's character. This service owns the
## pairing + the slot ledger; it does not own the agent's loop (that is
## AgentCoordinator) and it does not own the character (that is
## AccountService).
##
## The slot ladder (labs/prd-monetization.md sec 43, "The Agent Ledger"):
##   - the FIRST agent is free (production floor: DEFAULT_FREE_SLOTS).
##   - agents 2..10 cost Concord Sigils, progressively more expensive, in
##     ONE-TIME unlock purchases (an agent slot is owned forever, not
##     rented). The design ceiling is MAX_SLOTS = 10.
##   - the DEVELOPMENT/TESTING floor is generous: SYN_AGENT_DEV_SLOTS=5
##     grants the full 6-seat party (1 human + 5 agents) for free, so
##     devs and testers never pay to build. Production trims to 1 free.
##
## Email binding is the account floor (guest play is retired); the hosted
## auth provider is a later lane. Here we only enforce the pairing: no
## account, no agent.
##
## Autoload: NO class_name (AGENTS rule). Read-only access to AccountService
## and the ONE purse (InventoryComponent via InventoryService); spend rides
## the same add_currency/remove_currency ledger every other sink uses.
extends Node

const CURRENCY_ID := "currency_concord_sigil"
const DictStore = preload("res://adapters/persistence/dict_store.gd")
const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind

## The production free floor: the first agent is free.
const DEFAULT_FREE_SLOTS: int = 1
## The development/testing floor: the full 6-seat party (1 human + 5
## agents) rides free when SYN_AGENT_DEV_SLOTS names it.
const DEV_FREE_SLOTS: int = 5
## The design ceiling ("up to 5 agents can play at once" -- a full
## 6-seat party: 1 human + 5 agents). The agent CHARACTERS live on the
## human's subaccount (up to 10, the normal character cap); this ladder
## caps how many may PLAY concurrently.
const MAX_SLOTS: int = 5

## The slot prices are data: data/balance/agent_slots.tres. This service
## owns the free floor, the cap and the debit/grant gate.
const DATA_ID := "agent_slots"
var _balance_cache: AgentSlotBalanceData = null

func _balance_data() -> AgentSlotBalanceData:
	if _balance_cache != null and _balance_cache.is_valid():
		return _balance_cache
	var ds = _node("DataService")
	if ds == null or not ds.has_method("get_agent_slot_balance"):
		return null
	_balance_cache = ds.get_agent_slot_balance()
	if _balance_cache == null or not _balance_cache.is_valid():
		GameLog.warn("AgentRoster: balance record %s is missing or invalid" % DATA_ID)
		return null
	return _balance_cache

func _slot_price(slot: int) -> int:
	var balance := _balance_data()
	if balance == null:
		return -1
	return int(balance.slot_prices.get(slot, -1))

## The coordinator is the source of truth for live agent handles.
const _COORDINATOR := "AgentCoordinator"
const _KV_PREFIX := "agent_roster:"
const _KV_UNLOCKS := "agent_roster:unlocks"

signal agent_slot_unlocked(account_id: String, slot_index: int, price: int)
signal agent_attached(account_id: String, handle: String, slot_index: int)
signal agent_detached(account_id: String, handle: String)

# account_id -> { slot_index: handle }
var _attachments: Dictionary = {}
# account_id -> [int] owned slot indices (>= 1)
var _unlocks: Dictionary = {}
# The live session account (set on login; drives the logout leg).
var _session_account: String = ""


func _ready() -> void:
	_load_state()
	GameLog.info("AgentRoster: Ready (%d accounts with unlocked slots)" % _unlocks.size())
	# The presence gate's close leg (labs/prd-agent-play.md sec 17.2): when
	# the human goes idle past the agent timeout, their agents leave play.
	# Deferred so the AFK clock (a sibling autoload) is ready first.
	_bind_presence_gate.call_deferred()


## Wire the AFK clock's idle signal into the unseat leg, and the login
## session into the logout leg (labs/prd-agent-play.md sec 17.2: "human
## logout logs the agents out too"). Deferred + guarded (script-mode probes
## mount no clock/login; a re-enter must not double-connect).
func _bind_presence_gate() -> void:
	var act := _node("ActivityService")
	if act != null:
		if act.has_signal("went_idle") and not act.went_idle.is_connected(_on_human_idle):
			act.went_idle.connect(_on_human_idle)
		# The graceful warning (sec 17.2): alert the human BEFORE the
		# timeout lands, so the logout is never a surprise.
		if act.has_signal("idle_warning") and not act.idle_warning.is_connected(_on_idle_warning):
			act.idle_warning.connect(_on_idle_warning)
	var ls := _node("LoginService")
	if ls != null:
		if ls.has_signal("login_succeeded") and not ls.login_succeeded.is_connected(_on_login):
			ls.login_succeeded.connect(_on_login)
		if ls.has_signal("logged_out") and not ls.logged_out.is_connected(_on_logout):
			ls.logged_out.connect(_on_logout)


## Track the live session account so logout can pull its agents out.
func _on_login(account_id: String) -> void:
	_session_account = account_id


## The human logged out: their agents leave play and the clock is dropped.
func _on_logout() -> void:
	var account_id: String = _session_account
	_session_account = ""
	if account_id == "":
		return
	var left: int = leave_all(account_id)
	var act := _node("ActivityService")
	if act != null and act.has_method("forget"):
		act.forget(account_id)
	GameLog.info("AgentRoster: %s logged out - %d agent(s) left play" % [account_id, left])


# == Public API =========================================================

## The number of agent slots this account may use: the free floor, plus
## every slot it has paid for, capped at the design ceiling.
func effective_slots(account_id: String) -> int:
	var owned: Array = _unlocks.get(account_id, [])
	var n: int = free_floor() + owned.size()
	return min(n, MAX_SLOTS)


## The free floor for THIS process: the production default, or the
## development/testing floor when SYN_AGENT_DEV_SLOTS names one.
func free_floor() -> int:
	var raw := OS.get_environment("SYN_AGENT_DEV_SLOTS")
	if raw.strip_edges() != "":
		var n := int(raw)
		if n > 0:
			return min(n, MAX_SLOTS)
	return DEFAULT_FREE_SLOTS

## The live agents (coordinator handles) attached to this account.
func agents_of(account_id: String) -> Array:
	var map: Dictionary = _attachments.get(account_id, {})
	var out: Array = map.values()
	out.sort()
	return out

## How many agent slots this account has free right now.
func available_slots(account_id: String) -> int:
	return effective_slots(account_id) - agents_of(account_id).size()

## Is this account allowed to attach one more agent?
func can_attach(account_id: String) -> Dictionary:
	if account_id.strip_edges() == "":
		return {"ok": false, "reason": "an account is required (guest play is retired)"}
	if available_slots(account_id) <= 0:
		return {"ok": false, "reason": "no free agent slots - unlock one with sigils (you have %d of %d)" % [agents_of(account_id).size(), effective_slots(account_id)]}
	return {"ok": true}

## Attach a live coordinator agent to this account. 1:1 -- a handle belongs
## to exactly one account.
func attach(account_id: String, handle: String) -> Dictionary:
	if account_id.strip_edges() == "":
		return {"ok": false, "reason": "an account is required (guest play is retired)"}
	if handle.strip_edges() == "":
		return {"ok": false, "reason": "an agent handle is required"}
	if not _coordinator_has(handle):
		return {"ok": false, "reason": "no agent '%s' is registered with the coordinator" % handle}
	if owner_of(handle) != "":
		return {"ok": false, "reason": "agent '%s' is already attached to %s" % [handle, owner_of(handle)]}
	var gate: Dictionary = can_attach(account_id)
	if not gate.get("ok", false):
		return gate
	# The attached agent needs a home account (sec 17.1): the human's ONE
	# managed subaccount. Ensure it exists so the agent's characters link
	# somewhere real. Idempotent; a missing AccountService is not fatal
	# (script-mode probes), the attach still stands.
	_ensure_home_account(account_id)
	var map: Dictionary = _attachments.get(account_id, {})
	var slot: int = _next_slot(account_id)
	map[slot] = handle
	_attachments[account_id] = map
	_persist_account(account_id)
	agent_attached.emit(account_id, handle, slot)
	GameLog.info("AgentRoster: %s attached agent %s (slot %d)" % [account_id, handle, slot])
	return {"ok": true, "slot_index": slot, "handle": handle}

## Detach a handle from whatever account owns it.
func detach(handle: String) -> bool:
	var owner_id: String = owner_of(handle)
	if owner_id == "":
		return false
	var map: Dictionary = _attachments.get(owner_id, {})
	for slot in map.keys():
		if map[slot] == handle:
			map.erase(slot)
			break
	_attachments[owner_id] = map
	_persist_account(owner_id)
	agent_detached.emit(owner_id, handle)
	GameLog.info("AgentRoster: %s detached agent %s" % [owner_id, handle])
	return true

## The account that owns a handle, or "" if unattached.
func owner_of(handle: String) -> String:
	for account_id in _attachments.keys():
		var map: Dictionary = _attachments[account_id]
		if map.values().has(handle):
			return account_id
	return ""

## The one-time sigil price of the next slot this account could buy, or -1
## when the ladder is exhausted (the spare is not for sale).
func next_slot_price(account_id: String) -> int:
	var slot: int = free_floor() + _unlocks.get(account_id, []).size() + 1
	if slot > MAX_SLOTS:
		return -1
	return _slot_price(slot)

## Unlock the next priced agent slot, debiting Concord Sigils from the ONE
## purse. Refuses honestly when there is no priced slot left or the purse is
## short (naming the exact need). A failed debit never grants the slot.
func unlock_next_slot(account_id: String) -> Dictionary:
	if account_id.strip_edges() == "":
		return {"ok": false, "reason": "an account is required (guest play is retired)"}
	var slot: int = free_floor() + _unlocks.get(account_id, []).size() + 1
	if slot > MAX_SLOTS:
		return {"ok": false, "reason": "the agent ladder is full (%d slots)" % MAX_SLOTS}
	var balance := _balance_data()
	if balance == null:
		return {"ok": false, "reason": "agent slot pricing unavailable"}
	var price: int = int(balance.slot_prices.get(slot, -1))
	if price < 0:
		return {"ok": false, "reason": "slot %d is not for sale" % slot}
	var inv = _inventory_of(account_id)
	if inv == null:
		return {"ok": false, "reason": "no purse found for this account"}
	if int(inv.get_currency_amount(CURRENCY_ID)) < price:
		return {"ok": false, "reason": "not enough Concord Sigils for slot %d (need %d, have %d)" % [slot, price, int(inv.get_currency_amount(CURRENCY_ID))]}
	if not inv.remove_currency(CURRENCY_ID, price):
		# The books never take sigils without granting the slot; a refused
		# debit is a hard stop, not a silent loss.
		GameLog.error("AgentRoster: sigil debit failed for %s slot %d - no slot granted" % [account_id, slot])
		return {"ok": false, "reason": "the sigil debit was refused - no slot granted"}
	var owned: Array = _unlocks.get(account_id, [])
	owned.append(slot)
	_unlocks[account_id] = owned
	_persist_account(account_id)
	agent_slot_unlocked.emit(account_id, slot, price)
	GameLog.info("AgentRoster: %s unlocked slot %d for %d sigils" % [account_id, slot, price])
	return {"ok": true, "slot_index": slot, "price": price, "slots": effective_slots(account_id)}

## The public board (a surface reads this; never invents a number).
func board(account_id: String) -> Dictionary:
	return {
		"account_id": account_id,
		"effective_slots": effective_slots(account_id),
		"used_slots": agents_of(account_id).size(),
		"available_slots": available_slots(account_id),
		"agents": agents_of(account_id),
		"next_slot_price": next_slot_price(account_id),
		"sigils": _sigils_of(account_id),
	}


# == Party bridge (AgentRoster -> PartyService) =========================
##
## The law (labs/prd-agent-play.md sec 12, 17): an attached agent is a
## SEPARATE player body that parties WITH its human (never the human's
## character). This section is the one seam that seats an attached agent
## into its human's party, and it is gated by presence: an agent may only
## be seated while the human is online and not AFK (can_play). Seating
## rides PartyService.add_member (the programmatic join) with the human as
## the leader, so every party consumer sees ordinary membership.

signal agent_seated(account_id: String, handle: String, party_id: String)
signal agent_unseated(account_id: String, handle: String)
signal agent_despawned(account_id: String, handle: String, entity_id: String)
signal agent_despawn_refused(account_id: String, handle: String, reason: String)


## The presence gate (labs/prd-agent-play.md sec 17.2): an agent lane is
## closed unless the parent human is online AND active. Reads the AFK clock
## (ActivityService); a missing clock fails CLOSED (no accidental play).
func can_play(account_id: String) -> Dictionary:
	if account_id.strip_edges() == "":
		return {"ok": false, "reason": "an account is required"}
	var act := _node("ActivityService")
	if act == null or not act.has_method("is_active"):
		return {"ok": false, "reason": "no activity clock is mounted (the presence gate is closed)"}
	if not act.is_active(account_id, "agent"):
		return {"ok": false, "reason": "the human is offline or AFK - agents may not play"}
	# sec 17.2: the gate keys on the human being IN-WORLD, not merely
	# authenticated. Only the session human is checkable here; a remote
	# account defers to the body resolution in seat_agent (which fails
	# closed when the live body is not resolvable).
	var ls := _node("LoginService")
	if ls != null and ls.has_method("get_current_account_id") \
			and str(ls.get_current_account_id()) == account_id:
		var pm := _node("PlayerManager")
		if pm != null and "local_player" in pm:
			var lp = pm.local_player
			if lp == null or not is_instance_valid(lp):
				return {"ok": false, "reason": "the human is not in the world yet - agents may not play"}
	return {"ok": true}


## Seat an attached agent's character into its human's party. Best-effort
## and honest: refuses by name when the gate is closed, when the human's
## live body is not resolvable, or when the agent has no character yet.
func seat_agent(account_id: String, handle: String) -> Dictionary:
	if owner_of(handle) != account_id:
		return {"ok": false, "reason": "agent '%s' is not attached to %s" % [handle, account_id]}
	var gate: Dictionary = can_play(account_id)
	if not gate.get("ok", false):
		return gate
	var human: String = _human_entity(account_id)
	if human == "":
		return {"ok": false, "reason": "the human's live body is not resolvable for this account"}
	# THE BODY (labs/prd-agent-play.md sec 1/7): an agent is a player, so a
	# seat needs a body. When the body service is mounted, spawn one when the
	# agent has none yet (first seat, or after a manual re-enable) and reuse
	# the live one otherwise. With no body service (a unit probe with no
	# world), keep the legacy behavior: seat by the id already on the record.
	var agent: String = _agent_entity(handle)
	if _node("AgentBodyService") != null and _find_body(agent) == null:
		var spawned: Dictionary = _spawn_agent_body(account_id, handle, agent)
		if spawned.get("ok", false):
			agent = String(spawned.get("entity_id", ""))
		elif agent == "":
			# No body and no character id: the seat cannot be honest.
			return spawned
		# else: no world to spawn into, but the agent already has a character
		# id -- seat by id (the legacy/unit path; a real globe always spawns).
	if agent == "":
		return {"ok": false, "reason": "agent '%s' has no character to seat" % handle}
	var ps := _party_service()
	if ps == null:
		return {"ok": false, "reason": "no PartyService is mounted"}
	var party: Dictionary = ps.get_player_party(human)
	var party_id: String = String(party.get("id", ""))
	if party_id == "":
		party_id = String(ps.create_party(human))
		if party_id == "":
			return {"ok": false, "reason": "could not open a party for the human"}
	var res: Dictionary = ps.add_member(party_id, agent, human)
	if bool(res.get("ok", false)):
		agent_seated.emit(account_id, handle, party_id)
		GameLog.info("AgentRoster: seated agent %s in party %s (human %s)" % [handle, party_id, human])
	return res


## Unseat an agent (it left the party). Honest: false when the agent has no
## live body or was not in a party.
func unseat_agent(handle: String) -> bool:
	var agent: String = _agent_entity(handle)
	if agent == "":
		return false
	var ps := _party_service()
	if ps == null:
		return false
	if ps.get_player_party(agent).is_empty():
		return false
	var ok: bool = bool(ps.leave_party(agent))
	if ok:
		agent_unseated.emit(owner_of(handle), handle)
		GameLog.info("AgentRoster: unseated agent %s" % handle)
	return ok


## Seat every attached agent of an account (best-effort; returns the rows).
func seat_all(account_id: String) -> Array:
	var out: Array = []
	for handle in agents_of(account_id):
		out.append(seat_agent(account_id, String(handle)))
	return out


## Unseat every attached agent of an account. Returns how many left.
func unseat_all(account_id: String) -> int:
	var n := 0
	for handle in agents_of(account_id):
		if unseat_agent(String(handle)):
			n += 1
	return n


## Leave play (labs/prd-agent-play.md sec 17.2): unseat from the party, then
## SAVE + despawn the body -- "bodies are saved and despawned, not left
## standing." This is the leg the presence gate fires (idle / logout).
func leave_play(handle: String) -> bool:
	# The seat is closing: a parked approval can never be signed now, so it is
	# decided as a rejection (an `approval` event) instead of left to rot. This
	# is the presence clock's leg, not a new timer (prd-agent-lane sec 5).
	var coord := _node("AgentCoordinator")
	if coord != null and coord.has_method("expire_parked"):
		coord.expire_parked([handle])
	var unseated: bool = unseat_agent(handle)
	var res: Dictionary = despawn_agent(handle)
	return unseated or bool(res.get("ok", false))


## Leave play for every attached agent of an account. Returns how many left.
func leave_all(account_id: String) -> int:
	var n := 0
	for handle in agents_of(account_id):
		if leave_play(String(handle)):
			n += 1
	return n


## Save an agent's body, then remove it from the world. Honest: refuses by
## name when the agent has no character, the body is not resolvable, or the
## save fails (we never destroy a body we could not bank). Emits
## agent_despawned on success, agent_despawn_refused otherwise.
func despawn_agent(handle: String) -> Dictionary:
	var account_id: String = owner_of(handle)
	var agent: String = _agent_entity(handle)
	if agent == "":
		return _refuse_despawn(account_id, handle, "agent '%s' has no character to despawn" % handle)
	var body: Node = _find_body(agent)
	if body == null:
		return _refuse_despawn(account_id, handle, "the agent's body is not resolvable")
	var pp := _node("PlayerProgress")
	if pp == null or not pp.has_method("save_player"):
		return _refuse_despawn(account_id, handle, "no PlayerProgress is mounted (cannot bank the body)")
	if not bool(pp.save_player(body, "agent_logout")):
		return _refuse_despawn(account_id, handle, "the body could not be saved; it was left standing")
	# Tear the body down through the body service ONLY when the service
	# actually owns it (it spawned it). A body registered some other way
	# (a unit probe) is removed directly, so this leg is honest either way.
	var bodies := _node("AgentBodyService")
	var svc_owns: bool = bodies != null and bodies.has_method("body_for") \
		and bodies.body_for(handle) != null
	if svc_owns and bodies.has_method("despawn"):
		bodies.despawn(handle)
	else:
		var es := _node("EntityService")
		if es != null and es.has_method("unregister_entity"):
			es.unregister_entity(body, "agent_logout")
		if is_instance_valid(body):
			body.queue_free()
	agent_despawned.emit(account_id, handle, agent)
	GameLog.info("AgentRoster: despawned agent %s (body %s, saved)" % [handle, agent])
	return {"ok": true, "entity_id": agent}


## Re-enable an agent after an AFK/logout despawn (labs/prd-agent-play.md sec
## 17.2: agents do NOT auto-respawn; the human re-enables them manually).
## Spawns a fresh body (the old one was banked + freed) and seats it again.
## Honest refusal by name when the gate is shut (still AFK) or the body
## cannot be created (no world).
func re_enable(account_id: String, handle: String) -> Dictionary:
	if owner_of(handle) != account_id:
		return {"ok": false, "reason": "agent '%s' is not attached to %s" % [handle, account_id]}
	var gate: Dictionary = can_play(account_id)
	if not gate.get("ok", false):
		return gate
	# The body may still be banked-and-gone while the party seat lingers (a
	# despawn does not unseat). Clear a stale seat so the re-seat is clean.
	unseat_agent(handle)
	if _find_body(_agent_entity(handle)) != null:
		return {"ok": true, "handle": handle, "already": true}
	return seat_agent(account_id, handle)


## Re-enable EVERY attached agent that is currently out of play (the
## welcome-back button). Returns {ok, re_enabled: [...], refused: [...]}.
func re_enable_all(account_id: String) -> Dictionary:
	var done: Array = []
	var refused: Array = []
	for h in agents_of(account_id):
		var res: Dictionary = re_enable(account_id, String(h))
		if bool(res.get("ok", false)):
			done.append(String(h))
		else:
			refused.append({"handle": String(h), "reason": String(res.get("reason", ""))})
	return {"ok": true, "re_enabled": done, "refused": refused}


## Spawn a body for an agent via AgentBodyService (the body owner). Honest
## when the service is not mounted (a probe with no world says so).
func _spawn_agent_body(account_id: String, handle: String, entity_id: String = "") -> Dictionary:
	var bodies := _node("AgentBodyService")
	if bodies == null or not bodies.has_method("spawn"):
		return {"ok": false, "reason": "no AgentBodyService is mounted (cannot seat a body)"}
	var opts: Dictionary = {}
	if entity_id != "":
		opts["entity_id"] = entity_id
	return bodies.spawn(account_id, handle, opts)


func _refuse_despawn(account_id: String, handle: String, reason: String) -> Dictionary:
	agent_despawn_refused.emit(account_id, handle, reason)
	GameLog.warn("AgentRoster: despawn of %s refused - %s" % [handle, reason])
	return {"ok": false, "reason": reason}


# == Internals ==========================================================

func _node(name: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath(name))


func _party_service() -> Node:
	return _node("PartyService")


## The human's LIVE character id, resolved only for the local/session human
## (the account whose login owns this process). A remote human is not
## resolvable here yet, and we say so rather than guess an identity.
func _human_entity(account_id: String) -> String:
	var ls := _node("LoginService")
	if ls == null or not ls.has_method("get_current_account_id"):
		return ""
	if str(ls.get_current_account_id()) != account_id:
		return ""
	var pm := _node("PlayerManager")
	if pm == null or not ("local_player" in pm):
		return ""
	var lp = pm.local_player
	if lp != null and is_instance_valid(lp) and "entity_id" in lp:
		return str(lp.entity_id)
	return ""


## Resolve a body node from its character id (the live entity registry).
## "" / stale ids resolve to null.
func _find_body(entity_id: String) -> Node:
	if entity_id == "":
		return null
	var es := _node("EntityService")
	if es == null or not es.has_method("get_entity"):
		return null
	var e = es.get_entity(entity_id)
	if e is Node and is_instance_valid(e):
		return e
	return null


## The agent's character id, read from the coordinator record (the honest
## handle -> character link; "" until the door assigns one).
func _agent_entity(handle: String) -> String:
	var coord := _coordinator()
	if coord == null or not coord.has_method("get_agent"):
		return ""
	var rec: Dictionary = coord.get_agent(handle)
	return String(rec.get("entity_id", ""))


## The human is nearing the agent timeout: alert them (sec 17.2, the
## graceful warning). Filtered to the SESSION account -- another account's
## idle clock must not speak to this player. Non-agent purposes stay quiet
## (only the agent lane is our concern).
func _on_idle_warning(account_id: String, purpose: String, seconds_remaining: float) -> void:
	if purpose != "agent" or account_id != _session_account:
		return
	if NotificationService:
		NotificationService.notify(
			NotifKind.AGENT_PRESENCE,
			"You have been idle; your agents will be logged out in %ds" % int(seconds_remaining),
			"AgentRoster",
			"agent_idle:%s" % account_id,
			{"account_id": account_id, "seconds_remaining": seconds_remaining},
			account_id
		)
	GameLog.info("AgentRoster: idle warning for %s (%ds to agent logout)" % [account_id, int(seconds_remaining)])


## The human went idle (or logged out): their agents leave play, starting
## with the party, then saves + despawns the body (sec 17.2).
func _on_human_idle(account_id: String, purpose: String) -> void:
	if purpose != "agent":
		return
	var left: int = leave_all(account_id)
	GameLog.info("AgentRoster: human %s idle - %d agent(s) left play" % [account_id, left])


func _next_slot(account_id: String) -> int:
	var used: Dictionary = _attachments.get(account_id, {})
	var slot: int = 1
	while used.has(slot):
		slot += 1
	return slot

func _sigils_of(account_id: String) -> int:
	var inv = _inventory_of(account_id)
	if inv == null:
		return 0
	return int(inv.get_currency_amount(CURRENCY_ID))

## Ensure the human's managed subaccount exists (the agent's home account).
## Returns the subaccount id, or "" when AccountService is absent / refuses.
func _ensure_home_account(account_id: String) -> String:
	var acct := _node("AccountService")
	if acct == null or not acct.has_method("ensure_subaccount"):
		return ""
	return String(acct.ensure_subaccount(account_id))


func _coordinator() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath(_COORDINATOR))

func _coordinator_has(handle: String) -> bool:
	var coord := _coordinator()
	if coord == null or not coord.has_method("get_agent"):
		return false
	return not (coord.get_agent(handle) as Dictionary).is_empty()

func _inventory_of(account_id: String) -> InventoryComponent:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	var svc := tree.root.get_node_or_null(NodePath("InventoryService"))
	if svc == null or not svc.has_method("get_inventory"):
		return null
	var inv = svc.get_inventory(account_id)
	if inv == null or not is_instance_valid(inv):
		return null
	return inv

func _kv() -> DictStore:
	return DictStore.new()

func _persist_account(account_id: String) -> void:
	var store := _kv()
	var blob := {
		"attachments": _attachments.get(account_id, {}),
		"unlocks": _unlocks.get(account_id, []),
	}
	store.set_value(_KV_PREFIX + account_id, blob)

func _load_state() -> void:
	var store := _kv()
	var keys: Array = store.all_keys()
	for key in keys:
		var k := String(key)
		if not k.begins_with(_KV_PREFIX):
			continue
		var account_id := k.substr(_KV_PREFIX.length())
		var blob = store.get_value(k)
		if not (blob is Dictionary):
			continue
		var att = blob.get("attachments", {})
		if att is Dictionary and not att.is_empty():
			# JSON stringifies int keys -- normalize back to int.
			var norm: Dictionary = {}
			for slot in att.keys():
				norm[int(slot)] = String(att[slot])
			_attachments[account_id] = norm
		var unlocks = blob.get("unlocks", [])
		if unlocks is Array and not unlocks.is_empty():
			var ul: Array = []
			for s in unlocks:
				ul.append(int(s))
			_unlocks[account_id] = ul
