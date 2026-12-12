extends SceneTree

## General ("shared verb") skills -- the class-agnostic skills every class
## starts with (Bind, Recover), authored under data/skills/general/ with
## required_class == "".
##
## Contracts frozen here:
##   1. DataService.get_general_skills() returns them, id-sorted, and every
##      one carries no required_class (a class tag would hide it from every
##      other class).
##   2. The runtime class gate actually lets ANY class cast them: the combat
##      Skill.can_cast passes a general skill for a caster of a foreign
##      class, and still refuses a class-owned skill for the wrong class.
##   3. _setup_starting_skills loads the CLASS KIT first and the general pool
##      after it. Round 81 reversed this: a pool that led the bar pushed a
##      warrior's own kit to slots 11-12, past the eight keys, so a level-1
##      hero could not attack with a class skill. The kit leads; the shared
##      verbs stay in the same bar behind it (see test_skillbar_reach).
##
## Run: godot --headless --path . --script res://tests/test_general_skills.gd

const CombatSkill = preload("res://core/combat/skill.gd")

var _passed: int = 0
var _failed: int = 0

func _init() -> void:
        call_deferred("_run")

func _ok(msg: String) -> void:
        _passed += 1
        print("  [OK] ", msg)

func _fail(msg: String) -> void:
        _failed += 1
        print("  [FAIL] ", msg)

func _finish() -> void:
        print("--- GENERAL SKILLS: %d passed, %d failed ---" % [_passed, _failed])
        quit(0 if _failed == 0 else 1)

## Minimal caster: Skill.can_cast reads character_class / level / resources
## off the Node it is handed, so a bare Node with those vars answers it.
class FakeCaster extends Node:
        var character_class: String = ""
        var level: int = 1
        var current_mana: int = 1000
        var current_stamina: int = 1000
        var current_health: int = 1000

func _caster(class_id: String) -> Node:
        var c := FakeCaster.new()
        c.character_class = class_id
        return c

func _run() -> void:
        var ds = get_root().get_node_or_null("DataService")
        if ds == null:
                _fail("DataService autoload missing")
                _finish()
                return

        var generals: Array = ds.get_general_skills()
        if generals.is_empty():
                _fail("get_general_skills() returned nothing (no shared verbs authored)")
                _finish()
                return
        _ok("general skills present (%d): %s" % [generals.size(), _general_ids(generals)])

        var ids: Array = []
        for g in generals:
                ids.append(str(g.id))

        var tagged: Array = []
        for g in generals:
                if str(g.required_class) != "":
                        tagged.append(str(g.id))
        if tagged.is_empty():
                _ok("every general skill is class-agnostic (required_class == \"\")")
        else:
                _fail("general skills carrying a required_class (hidden from other classes): %s" % ", ".join(tagged))

        # The general set must match the files under data/skills/general/:
        # a file there that got a required_class (and so dropped out of the
        # list) is a hidden regression, not an empty set.
        var authored: Array = []
        var gdir := DirAccess.open("res://data/skills/general")
        if gdir != null:
                gdir.list_dir_begin()
                var gf := gdir.get_next()
                while gf != "":
                        if gf.ends_with(".tres"):
                                authored.append(gf.trim_suffix(".tres"))
                        gf = gdir.get_next()
        authored.sort()
        var returned: Array = ids.duplicate()
        returned.sort()
        if authored == returned:
                _ok("get_general_skills() matches the authored general/ set (%d)" % authored.size())
        else:
                _fail("general/ files %s != returned %s (a general skill was tagged or dropped)" % [", ".join(authored), ", ".join(returned)])

        # Id-sorted for a deterministic skillbar.
        var sorted_ids := ids.duplicate()
        sorted_ids.sort()
        if ids == sorted_ids:
                _ok("general skills come back id-sorted")
        else:
                _fail("general skills are not id-sorted: %s" % ", ".join(ids))

        # The shared-verb band: 5-10 common skills (bind/stun/slow/regen/
        # shield/purge/sprint/recover), so every species and class has a
        # meaningful baseline kit without crowding the skillbar.
        var n_general: int = ids.size()
        if n_general >= 5 and n_general <= 10:
                _ok("the shared-verb set sits in the 5-10 band (%d)" % n_general)
        else:
                _fail("the shared-verb set is outside 5-10 (%d): %s" % [n_general, ", ".join(ids)])

        # Every shared verb is upgradable (a book exists for it).
        var not_up: Array = []
        for g in generals:
                if not g.upgradable:
                        not_up.append(str(g.id))
        if not_up.is_empty():
                _ok("every shared verb is upgradable")
        else:
                _fail("shared verbs that are NOT upgradable: %s" % ", ".join(not_up))

        # The class gate: a general skill casts for a foreign class; a
        # class-owned skill does not.
        var bind_schema = ds.get_skill("general_bind")
        if bind_schema == null:
                _fail("general_bind did not load")
        else:
                var bind = CombatSkill.from_schema(bind_schema)
                var foreign: Node = _caster("human_warrior")
                if bind.can_cast(foreign):
                        _ok("a human_warrior can cast general_bind (class gate passes)")
                else:
                        _fail("a foreign class could NOT cast the general skill general_bind")

                var void_schema = ds.get_skill("akkan_void_slash")
                if void_schema == null:
                        _fail("akkan_void_slash did not load (needed for the negative leg)")
                else:
                        var void_slash = CombatSkill.from_schema(void_schema)
                        if not void_slash.can_cast(foreign):
                                _ok("the same human_warrior is refused akkan_void_slash (owner akkan_attacker)")
                        else:
                                _fail("a foreign class cast a class-owned skill -- the class gate is open")
                        if void_slash.can_cast(_caster("akkan_attacker")):
                                _ok("akkan_attacker can cast its own akkan_void_slash")
                        else:
                                _fail("akkan_attacker was refused its own class skill")

        # The kit leads and the shared verbs follow: source contract on the
        # loader (the full body boot is covered by test_skillbar_reach).
        var pb_script: GDScript = load("res://entities/player/player_base.gd")
        if pb_script == null:
                _fail("player_base.gd did not load")
        elif pb_script.source_code.contains("get_general_skills()"):
                _ok("_setup_starting_skills still pulls the general skills into the skillbar")
        else:
                _fail("_setup_starting_skills never reads get_general_skills()")

        # --- Teleport is a real, Bender-exclusive verb -----------------
        # The dead path: teleport_distance/applyTeleport existed with NO data
        # able to set them, so no skill ever teleported. The "teleport" effect
        # now feeds teleport_distance, and required_role keeps the verb in the
        # Bender family (Seer/Temporalist/Overclocker), the way res is healer-only.
        var phase_schema = ds.get_skill("akkan_seer_phase_shift")
        if phase_schema == null:
                _fail("akkan_seer_phase_shift did not load")
        else:
                var phase = CombatSkill.from_schema(phase_schema)
                if phase.teleport_distance > 0.0:
                        _ok("a teleport payload reaches the runtime (phase_shift distance %.0f)" % phase.teleport_distance)
                else:
                        _fail("teleport payload did not reach teleport_distance -- the effect is still dead")
                if int(phase.required_role) == 5:
                        _ok("phase_shift carries required_role == Role.BENDER")
                else:
                        _fail("phase_shift required_role is %d, expected 5" % int(phase.required_role))

        # The role gate in isolation: a skill with NO class gate but a Bender
        # role gate. A Bender passes; a Warrior is refused on role alone.
        var role_skill = CombatSkill.new()
        role_skill.required_role = 5
        if role_skill.can_cast(_caster("human_temporalist")) and role_skill.can_cast(_caster("synthetic_overclocker")):
                _ok("a Bender passes a Role.BENDER gate (temporalist + overclocker)")
        else:
                _fail("a Bender was refused a Role.BENDER skill")
        if not role_skill.can_cast(_caster("human_warrior")):
                _ok("a human_warrior is refused a Role.BENDER skill (role gate bites)")
        else:
                _fail("a non-Bender cast a Role.BENDER skill -- the role gate is open")
        var open_skill = CombatSkill.new()
        if open_skill.can_cast(_caster("human_warrior")):
                _ok("required_role == -1 leaves a skill open to every class")
        else:
                _fail("an ungated skill (required_role -1) refused a class")

        # The class-role helper resolves family membership by id.
        var CD = preload("res://core/schemas/character_data.gd")
        if CD.class_role("human_temporalist") == 5 and CD.class_role("human_cleric") == 6:
                _ok("class_role resolves the Bender (5) and Healer (6) families")
        else:
                _fail("class_role misresolved a family: temporalist=%d cleric=%d" % [CD.class_role("human_temporalist"), CD.class_role("human_cleric")])
        if not CD.class_has_role("human_warrior", 5):
                _ok("class_has_role refuses a Warrior for Role.BENDER")
        else:
                _fail("class_has_role let a Warrior into Role.BENDER")

        _finish()

func _general_ids(arr: Array) -> String:
        var out: Array = []
        for g in arr:
                out.append(str(g.id))
        return ", ".join(out)
