## AdminRank - the one ladder for privileged bodies: Admin > GM > Guide.
##
## Three roles, three KEYS, and a power opens only when every key it needs is
## present (WardGateService's doctrine, applied to the admin ladder):
##
##   Guide  -- a logged-in GM-class BODY (role 0). The floor of the ladder:
##             a reserved body and nothing else.
##   GM     -- that body AND the keyring's token mounts (the Skywarden in the
##             ownership ledger, `data/gates/gate_warden_keys.tres`).
##   Admin  -- that body, the keyring, AND an OWNER-level account.
##
## The BODY is the key the ladder stands on: no account level, however high,
## is privileged without one, so a leaked owner account on a normal character
## is refused. The account level is a claim about an ACCOUNT, so it is the
## LAST key, never the first -- and never alone.
##
## The live rank is read from the warden's own session book through
## WardGateService, never from a client claim. `rank_from_keys` is the pure
## rule (the gate test drives it directly); `of_player` is the live reader.
##
## Script-mode safe: autoloads resolve at runtime and the level constants come
## from the GameConfig script, so a `--script` test can preload this file (the
## documented parse-time autoload trap).
extends RefCounted

const GameConfigScript = preload("res://core/autoload/game_config.gd")
const Levels = GameConfigScript.Security

enum Rank { NONE = 0, GUIDE = 1, GM = 2, ADMIN = 3 }

const LABELS: Dictionary = {
	Rank.NONE: "none",
	Rank.GUIDE: "Guide",
	Rank.GM: "Game Master",
	Rank.ADMIN: "Admin",
}

## The gate whose keyring the GM rung reads. The rung is not a second copy of
## the key law: it asks the gate which keys the body holds.
const KEYRING_GATE: String = "gate_warden_keys"


## The human word for a rank, and the one place the ladder is spelled.
static func label(rank: int) -> String:
	return str(LABELS.get(int(rank), LABELS[Rank.NONE]))


## True when `rank` reaches `needed`. A rank of NONE satisfies a NONE demand,
## so an ungated power passes.
static func at_least(rank: int, needed: int) -> bool:
	if int(needed) <= int(Rank.NONE):
		return true
	return int(rank) >= int(needed)


## The rank a command's permission LEVEL demands. The account level is the
## first key a door checks, so the ladder asks for the body rung that level
## names and nothing higher.
static func required_for_level(level: int) -> int:
	if int(level) >= int(Levels.OWNER_LEVEL):
		return Rank.ADMIN
	if int(level) >= int(Levels.ADMIN_LEVEL):
		return Rank.GM
	if int(level) >= int(Levels.MOD_LEVEL):
		return Rank.GUIDE
	return Rank.NONE


## The pure rule: which keys a body holds (WardGateService.keys_held) and the
## account level decide the rung. A leg with no keys authored is true (no key
## required); a body that is not a GM class is NONE whatever else it holds.
static func rank_from_keys(keys: Dictionary, account_level: int) -> int:
	if not bool(keys.get("role", false)):
		return Rank.NONE
	if not bool(keys.get("mounts", false)):
		return Rank.GUIDE
	if not bool(keys.get("items", false)):
		return Rank.GUIDE
	if int(account_level) >= int(Levels.OWNER_LEVEL):
		return Rank.ADMIN
	return Rank.GM


## The live rung for a logged-in player: the session body's keys through the
## ward gate, plus the account level the caller already resolved. An empty id,
## a missing service or a body the gate cannot see is NONE (fail closed).
static func of_player(player_id: String, account_level: int) -> int:
	if player_id == "":
		return Rank.NONE
	var gate := _ward_gate()
	if gate == null or not gate.has_method("keys_held"):
		return Rank.NONE
	return rank_from_keys(gate.keys_held(player_id, KEYRING_GATE), account_level)


## Runtime autoload lookup (script-mode safe; a bare identifier here is the
## documented parse-time trap).
static func _ward_gate() -> Node:
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return null
	return (ml as SceneTree).root.get_node_or_null(NodePath("WardGateService"))
