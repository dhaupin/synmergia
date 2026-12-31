## test_ward_gate_closed.gd - the admin hard gate is CLOSED by default.
##
## probe_ward_gate proves the gate OPENS for a real warden and that the breach
## embargo works. This is the other half, and the half that matters: every way
## of failing to prove a key signal must leave the gate shut. A fail-closed
## contract is only meaningful if something also proves the gate can open, so
## every closed leg here sits beside the positive control at the top.
##
## Covers:
##   1. Positive control: the keyring OPENS for a warden (role + Skywarden), so
##      a green run cannot mean "everything is shut".
##   2. Identity legs: unknown rider, empty player id, a rider whose class id
##      does not resolve, a null gate record.
##   3. Role legs: no role, a warden's GM role refusing a LOWER role gate, a
##      corrupted role (-99, 99999).
##   4. Token legs: a mount nobody owns, an EMPTY-STRING mount entry (an empty
##      entry is not "no requirement"), a token item nobody holds.
##   5. Bad gate ids: empty, whitespace, unknown -- all closed, never defaulted
##      open.
##   6. The registry law: no SHIPPED gate may rely on role alone (a gate that
##      names no token mount and no token item is refused as data), and the
##      keyring record keeps filename == id.
##
## Script mode: autoloads resolved at runtime (WardGateService, RideService,
## DataService, GameManager), the documented trap that makes a preload of
## those scripts fail to parse.
## Exit 0 = all pass.

extends SceneTree

const WGD_STUB := "res://core/schemas/ward_gate_data.gd"
const CDS_STUB := "res://core/schemas/character_data.gd"
const CCL_STUB := "res://core/schemas/character_class.gd"

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("  WardGateClosed: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _ok(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  [PASS] %s %s" % [label, detail])
	else:
		_fail += 1
		print("  [FAIL] %s %s" % [label, detail])


## A gate record built in memory, so no test-only .tres ships.
## The exports are Array[String], so every assignment here goes through
## _mounts(): handing an untyped [] to one of them is an invalid assignment
## and leaves the property in a state the gate then reads as a failed leg.
func _gate(role: int, mounts: Array, items: Array = []) -> Resource:
	var g = _wg_data().new()
	g.id = "gate_probe_closed"
	g.key_role = role
	g.key_mount_ids = _mounts(mounts)
	g.key_items = _mounts(items)
	return g


func _wg_data() -> GDScript:
	return load(WGD_STUB)


func _cd(species: String, class_id: String, name: String) -> Resource:
	return load(CDS_STUB).new(species, class_id, name)


func _run() -> void:
	var gate_svc = root.get_node_or_null("WardGateService")
	var rides = root.get_node_or_null("RideService")
	var ds = root.get_node_or_null("DataService")
	var gm = root.get_node_or_null("GameManager")
	_ok(gate_svc != null, "WardGateService present")
	_ok(rides != null, "RideService present (the mount ledger)")
	_ok(ds != null, "DataService present (the gate registry)")
	_ok(gm != null, "GameManager present (the session book seam)")
	if gate_svc == null or rides == null or ds == null or gm == null:
		return

	var roles = load(CCL_STUB).Role
	var keyring: Resource = ds.get_gate("gate_warden_keys")
	_ok(keyring != null, "the keyring registry loads")
	if keyring == null:
		return

	# -- Riders. The session book is the role truth; nothing here is a client claim.
	gm.notify_player_entered_world("wgc_warden", _cd("human", "gm_human", "Warden"))
	gm.notify_player_entered_world("wgc_plain", _cd("human", "human_warrior", "Plain"))
	gm.notify_player_entered_world("wgc_ghost", _cd("human", "class_does_not_exist", "Ghost"))
	var plain_role: int = int(ds.get_character_class("human_warrior").role)

	# -- 1. Positive control. Without this the rest could pass by being broken.
	_ok(gate_svc.can_open("wgc_warden", "gate_warden_keys"),
		"POSITIVE CONTROL: a warden with the Skywarden opens the keyring")
	_ok(gate_svc.gate_open_for("wgc_warden", _gate(int(roles.GM), _mounts(["mount_gm_skywarden"]))),
		"POSITIVE CONTROL: every leg matching opens an in-memory gate")

	# -- 2. Identity.
	_ok(not gate_svc.can_open("wgc_nobody", "gate_warden_keys"),
		"an unknown rider is a CLOSED gate")
	_ok(not gate_svc.can_open("", "gate_warden_keys"),
		"an empty player id is closed (no anonymous key)")
	_ok(not gate_svc.can_open("wgc_ghost", "gate_warden_keys"),
		"a rider whose class id does not resolve is closed")
	_ok(not gate_svc.gate_open_for("wgc_warden", null),
		"a null gate record is closed (never defaulted open)")

	# -- 3. Role.
	_ok(not gate_svc.can_open("wgc_plain", "gate_warden_keys"),
		"a non-GM rider is closed even holding no keys")
	# ROLE IS THE ONLY VARIABLE in these two legs, so the gate carries no token:
	# a token here would let either refusal be caused by the mount instead of by
	# the role, which is exactly the confusion a control exists to prevent.
	var gm_on_plain_role: bool = gate_svc.gate_open_for("wgc_warden",
		_gate(plain_role, _mounts([])))
	_ok(not gm_on_plain_role,
		"a warden's GM role does NOT satisfy a lower role gate",
		"(role %d)" % plain_role)
	_ok(gate_svc.gate_open_for("wgc_plain", _gate(plain_role, _mounts([]))),
		"the same lower gate opens for a rider with that role (control)",
		"(role %d)" % plain_role)
	# And the token leg, for a NON-GM rider: the Skywarden is fail-closed to
	# grant (prd-ward-gate), so a plain rider holding the right role but not the
	# mount is closed. Holding the role does not substitute for the token.
	_ok(not gate_svc.gate_open_for("wgc_plain",
		_gate(plain_role, _mounts(["mount_gm_skywarden"]))),
		"a plain rider with the role but not the Skywarden is closed")
	_ok(not gate_svc.gate_open_for("wgc_warden", _gate(-99, _mounts([]))),
		"a corrupted role (-99) is closed for everyone")
	_ok(not gate_svc.gate_open_for("wgc_warden", _gate(99999, _mounts([]))),
		"a role that does not exist (99999) is closed")

	# -- 4. Tokens.
	_ok(not gate_svc.gate_open_for("wgc_warden",
		_gate(int(roles.GM), _mounts(["mount_nobody_owns"]))),
		"a mount nobody owns is closed")
	_ok(not gate_svc.gate_open_for("wgc_warden", _gate(int(roles.GM), _mounts([""]))),
		"an EMPTY-STRING mount entry is not 'no requirement' (closed)")
	_ok(not gate_svc.gate_open_for("wgc_warden",
		_gate(int(roles.GM), _mounts(["mount_gm_skywarden"]), ["item_nobody_holds"])),
		"a token item nobody holds is closed")
	_ok(not gate_svc.gate_open_for("wgc_plain", _gate(int(roles.GM), _mounts([]))),
		"role alone does not open the GM gate for a non-GM rider")

	# -- 5. Gate ids.
	_ok(not gate_svc.can_open("wgc_warden", ""), "an empty gate id is closed")
	_ok(not gate_svc.can_open("wgc_warden", "   "), "a whitespace gate id is closed")
	_ok(not gate_svc.can_open("wgc_warden", "gate_does_not_exist"),
		"an unknown gate id is closed, never defaulted open")
	_ok(not gate_svc.can_open("wgc_warden", "GATE_WARDEN_KEYS"),
		"a wrongly-cased gate id is closed (ids are exact)")

	# -- 6. The registry law.
	var all: Dictionary = ds.get_all_gates()
	_ok(not all.is_empty(), "the registry is not empty", "(%d gates)" % all.size())
	var role_only: Array = []
	var bad_id: Array = []
	for gate_id in all.keys():
		var g = all[gate_id]
		if g == null:
			continue
		if Array(g.key_mount_ids).is_empty() and Array(g.key_items).is_empty():
			role_only.append(str(gate_id))
		if str(g.id) != str(gate_id):
			bad_id.append("%s != %s" % [str(gate_id), str(g.id)])
	_ok(role_only.is_empty(),
		"no shipped gate relies on role alone (a token is required)",
		str(role_only))
	_ok(bad_id.is_empty(), "every shipped gate keeps filename == id", str(bad_id))
	_ok(int(keyring.key_role) == int(roles.GM),
		"the keyring demands the reserved GM role", "(role %d)" % int(keyring.key_role))
	_ok(Array(keyring.embargoed_items).is_empty(),
		"the registry ships with an empty embargo (a breach is a call, not data)")


func _mounts(ids: Array) -> Array:
	var out: Array[String] = []
	for id in ids:
		out.append(str(id))
	return out
