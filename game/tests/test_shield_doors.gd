## test_shield_doors -- a service-timed shield is read at BOTH damage doors.
##
## `DeathFeatures` owns TIMED invincibility (a respawn, a safe zone, a dungeon
## room's entry grace). Its predicate `should_block_damage` had NO caller until
## round 125: a granted shield read `is_invincible` true while the hit still
## landed. The fix wired ONE predicate (`Entity.service_shield_blocks`) into the
## two doors a body really takes damage at:
##   * `Entity.take_damage`          -- enemies, NPCs and bare bodies
##   * `HealthComponent.take_damage` -- a player body (PlayerBase routes here)
##
## This gate measures those doors on REAL bodies, and it pins that the respawn
## rule did not change shape when the room's entry grace joined it:
##   Config.RESPAWN.INVINCIBILITY_BLOCKS_PVP is true and ..._BLOCKS_ALL is
##   false, so a `respawn` shield turns away another PLAYER's blow and lets a
##   BOSS's blow land. The flags are READ, never copied: a retune moves the
##   verdict with the law.
##
## Legs:
##   A  the shield service and the two body scripts are up
##   B  fails-first: with no shield a hit LANDS at Entity.take_damage
##   C  an `instance_entry` shield stops that hit at the same door
##   D  fails-first: a real player body takes a hit at its own door
##   E  an `instance_entry` shield stops the hit at PlayerBase AND at the
##      health component underneath it
##   F  removing the shield makes the very next hit land again
##   G  a `respawn` shield blocks a player's blow and lets a boss's blow land
##   H  a SHORTER grant cannot shorten or re-name a running shield
##   I  `invincibility_reason` answers the held reason, and "" with no shield
##   J  a REAL enemy body reads the same shield at `Enemy.take_damage` (the
##      override that replaced the base door and lost the read)
##
## Run: godot --headless --path game --script res://tests/test_shield_doors.gd
extends SceneTree

## A hit small enough to leave health on both stage bodies.
const HIT: int = 40
const ENTRY_S: float = 10.0
const RESPAWN_S: float = 5.0
## Both stage bodies get more health than one hit, so a landed blow is a delta
## and never a corpse (a death would drag the respawn service into the reading).
const HEADROOM: int = 200

var _pass: int = 0
var _fail: int = 0
var _df: Node = null


func _initialize() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool, detail: String = "") -> bool:
	if cond:
		_pass += 1
		print("PASS  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fail += 1
		printerr("FAIL  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	return cond


func _finish() -> void:
	print("---")
	print("test_shield_doors: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)


## A source body of the named kind. `Entity.service_shield_blocks` reads exactly
## `source.entity_type` to decide PvP, so the stage builds the two kinds the law
## distinguishes instead of hand-waving a null source.
func _source(EntityScript: GDScript, kind: int, id: String):
	var body = EntityScript.new()
	body.entity_id = id
	body.display_name = id
	body.entity_type = kind
	return body


func _run() -> void:
	await process_frame
	_df = root.get_node_or_null("DeathFeatures")
	var EntityScript: GDScript = load("res://core/entities/entity.gd")
	var PB: GDScript = load("res://entities/player/player_base.gd")
	var ready: bool = _df != null and EntityScript != null and PB != null \
		and _df.has_method("grant_invincibility") \
		and _df.has_method("should_block_damage") \
		and _df.has_method("remove_invincibility") \
		and _df.has_method("invincibility_reason")
	_check("A the shield service and both body scripts are up", ready,
		"DeathFeatures=%s entity=%s player=%s reason_reader=%s" % [
			str(_df != null), str(EntityScript != null), str(PB != null),
			str(_df != null and _df.has_method("invincibility_reason"))])
	if not ready:
		_finish()
		return
	var boss = _source(EntityScript, EntityScript.EntityType.ENEMY, "shield_doors_boss")
	var rival = _source(EntityScript, EntityScript.EntityType.PLAYER, "shield_doors_rival")

	# -- B/C the BASE Entity door ------------------------------------------
	var bare = EntityScript.new()
	bare.entity_id = "shield_doors_bare"
	bare.display_name = "Shield Doors Bare"
	root.add_child(bare)
	await process_frame
	# Set AFTER the tree ran _ready, so these are the numbers the blows meet.
	bare.max_health = HEADROOM
	bare.current_health = HEADROOM
	var bare_hp: int = int(bare.current_health)
	var bare_open: int = int(bare.take_damage(HIT, boss))
	var bare_open_hp: int = int(bare.current_health)
	_check("B fails-first: with no shield a hit LANDS at Entity.take_damage",
		bare_open > 0 and bare_open_hp == bare_hp - bare_open,
		"request %d -> %d, HP %d -> %d" % [HIT, bare_open, bare_hp, bare_open_hp])

	_df.grant_invincibility("shield_doors_bare", ENTRY_S, "instance_entry")
	var bare_hp2: int = int(bare.current_health)
	var bare_blocked: int = int(bare.take_damage(HIT, boss))
	var bare_hp3: int = int(bare.current_health)
	_check("C an instance_entry shield stops that hit at Entity.take_damage",
		bare_blocked == 0 and bare_hp3 == bare_hp2,
		"request %d -> %d, HP %d -> %d, remaining %.2fs, reason '%s'" % [
			HIT, bare_blocked, bare_hp2, bare_hp3,
			float(_df.get_invincibility_remaining("shield_doors_bare")),
			str(_df.invincibility_reason("shield_doors_bare"))])

	# -- D/E the PLAYER door: PlayerBase -> HealthComponent ------------------
	var hero = PB.new()
	hero.entity_id = "shield_doors_hero"
	hero.display_name = "Shield Doors Hero"
	root.add_child(hero)
	await process_frame
	var hc = hero.health_component
	if not _check("D the player body carries the health component its door routes through",
		hc != null, "health_component=%s" % str(hc != null)):
		_finish()
		return
	hc.max_health = HEADROOM
	hc.current_health = HEADROOM
	var hero_hp: int = int(hc.current_health)
	var hero_open: int = int(hero.take_damage(HIT, boss))
	var hero_hp2: int = int(hc.current_health)
	_check("D-2 fails-first: with no shield a hit LANDS on the player body",
		hero_open > 0 and hero_hp2 == hero_hp - hero_open,
		"request %d -> %d, HP %d -> %d" % [HIT, hero_open, hero_hp, hero_hp2])

	_df.grant_invincibility("shield_doors_hero", ENTRY_S, "instance_entry")
	var hero_hp3: int = int(hc.current_health)
	var via_body: int = int(hero.take_damage(HIT, boss))
	var via_component: int = int(hc.take_damage(HIT, boss))
	var hero_hp4: int = int(hc.current_health)
	_check("E the entry shield stops the hit at PlayerBase AND at HealthComponent",
		via_body == 0 and via_component == 0 and hero_hp4 == hero_hp3,
		"PlayerBase -> %d, HealthComponent -> %d, HP %d -> %d, remaining %.2fs" % [
			via_body, via_component, hero_hp3, hero_hp4,
			float(_df.get_invincibility_remaining("shield_doors_hero"))])

	# -- F removal is the other half of the grant --------------------------
	_df.remove_invincibility("shield_doors_hero", "test_shield_doors")
	var cleared_reason: String = str(_df.invincibility_reason("shield_doors_hero"))
	var hero_hp5: int = int(hc.current_health)
	var after_removal: int = int(hero.take_damage(HIT, boss))
	var hero_hp6: int = int(hc.current_health)
	_check("F after the shield is removed the very next hit lands again",
		cleared_reason == "" and after_removal > 0 and hero_hp6 == hero_hp5 - after_removal,
		"reason '%s', request %d -> %d, HP %d -> %d" % [
			cleared_reason, HIT, after_removal, hero_hp5, hero_hp6])

	# -- G the RESPAWN rule keeps its shape --------------------------------
	# Read the flags off the service that holds them: a retune must move this
	# verdict, not leave a stale copy of the law here.
	var cfg = _df.Config
	var blocks_pvp: bool = bool(cfg.INVINCIBILITY_BLOCKS_PVP)
	var blocks_all: bool = bool(cfg.INVINCIBILITY_BLOCKS_ALL)
	_df.grant_invincibility("shield_doors_hero", RESPAWN_S, "respawn")
	var pvp_hp: int = int(hc.current_health)
	var pvp_hit: int = int(hero.take_damage(HIT, rival))
	var pvp_after: int = int(hc.current_health)
	var pvp_ok: bool = (pvp_hit == 0 and pvp_after == pvp_hp) if blocks_pvp \
		else (pvp_hit > 0 and pvp_after < pvp_hp)
	_check("G a respawn shield answers a PLAYER's blow by the authored PvP rule",
		pvp_ok, "blocks_pvp=%s, request %d -> %d, HP %d -> %d" % [
			str(blocks_pvp), HIT, pvp_hit, pvp_hp, pvp_after])
	var boss_hp: int = int(hc.current_health)
	var boss_hit: int = int(hero.take_damage(HIT, boss))
	var boss_after: int = int(hc.current_health)
	var boss_ok: bool = (boss_hit > 0 and boss_after < boss_hp) if not blocks_all \
		else (boss_hit == 0 and boss_after == boss_hp)
	_check("G-2 and lets a BOSS's blow behave by the authored all-damage rule",
		boss_ok, "blocks_all=%s, request %d -> %d, HP %d -> %d" % [
			str(blocks_all), HIT, boss_hit, boss_hp, boss_after])

	# -- H one deadline, one reason ----------------------------------------
	# The room's entry grace is running on the bare body. A shorter respawn
	# grant must not cut it short and must not re-name it.
	var held_reason: String = str(_df.invincibility_reason("shield_doors_bare"))
	var held_left: float = float(_df.get_invincibility_remaining("shield_doors_bare"))
	_df.grant_invincibility("shield_doors_bare", 2.0, "respawn")
	var after_reason: String = str(_df.invincibility_reason("shield_doors_bare"))
	var after_left: float = float(_df.get_invincibility_remaining("shield_doors_bare"))
	_check("H a SHORTER grant cannot shorten or re-name a running shield",
		held_reason == "instance_entry" and after_reason == "instance_entry" \
			and after_left >= held_left - 0.5,
		"before %.2fs '%s' -> after %.2fs '%s' (granted 2.0 s 'respawn')" % [
			held_left, held_reason, after_left, after_reason])

	# -- I the reason reader -----------------------------------------------
	var nobody: String = str(_df.invincibility_reason("shield_doors_no_such_body"))
	_check("I invincibility_reason answers '' for a body that holds no shield",
		nobody == "", "reason '%s'" % nobody)

	# -- J the ENEMY door: the override must read the same shield -----------
	# `Enemy.take_damage` replaces the base door and writes the health component
	# directly, so the base door's read never ran there: a granted shield read
	# `is_invincible` true while the enemy body still took the hit. Stage the
	# REAL subclass, not another bare Entity.
	var EnemyScript: GDScript = load("res://entities/enemy.gd")
	if not _check("J the real enemy script loads", EnemyScript != null):
		_finish()
		return
	var mob = EnemyScript.new()
	mob.entity_id = "shield_doors_mob"
	mob.display_name = "Shield Doors Mob"
	mob.starting_health = HEADROOM
	root.add_child(mob)
	await process_frame
	var mob_hc = mob.health_component
	if not _check("J the enemy body carries the health component its door writes",
		mob_hc != null, "health_component=%s" % str(mob_hc != null)):
		_finish()
		return
	var mob_hp: int = int(mob_hc.current_health)
	var mob_open: int = int(mob.take_damage(HIT, boss))
	var mob_hp2: int = int(mob_hc.current_health)
	_check("J-2 fails-first: with no shield a hit LANDS at Enemy.take_damage",
		mob_open > 0 and mob_hp2 == mob_hp - mob_open,
		"request %d -> %d, HP %d -> %d" % [HIT, mob_open, mob_hp, mob_hp2])

	_df.grant_invincibility("shield_doors_mob", ENTRY_S, "instance_entry")
	var mob_hp3: int = int(mob_hc.current_health)
	var mob_blocked: int = int(mob.take_damage(HIT, boss))
	var mob_hp4: int = int(mob_hc.current_health)
	_check("J-3 an instance_entry shield stops that hit at Enemy.take_damage",
		mob_blocked == 0 and mob_hp4 == mob_hp3,
		"request %d -> %d, HP %d -> %d, remaining %.2fs, reason '%s'" % [
			HIT, mob_blocked, mob_hp3, mob_hp4,
			float(_df.get_invincibility_remaining("shield_doors_mob")),
			str(_df.invincibility_reason("shield_doors_mob"))])

	_df.remove_invincibility("shield_doors_mob", "test_shield_doors")
	var mob_hp5: int = int(mob_hc.current_health)
	var mob_after: int = int(mob.take_damage(HIT, boss))
	var mob_hp6: int = int(mob_hc.current_health)
	_check("J-4 after the shield is removed the next hit lands again",
		mob_after > 0 and mob_hp6 == mob_hp5 - mob_after,
		"request %d -> %d, HP %d -> %d" % [HIT, mob_after, mob_hp5, mob_hp6])

	_df.remove_invincibility("shield_doors_bare", "test_shield_doors")
	bare.queue_free()
	mob.queue_free()
	hero.queue_free()
	boss.free()
	rival.free()
	await process_frame
	_finish()
