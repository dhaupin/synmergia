## Receipt: one generic walker over game/data/relations.json is the data-graph
## gate (step 2 of labs/prd-tres.md).
##
## The walker reads the declaration, loads every declared family once, extracts
## every declared edge value, and reports:
##   - dangling refs (baselined rows separated from hard failures)
##   - orphans (records in edge-targeted families that no record, code site or
##     display-name door names)
##   - cycles (per-edge base-field + target chains)
##   - schema-field coverage (edge fields declared on schema, record fields
##     declared on schema, every record _id/_ids field covered by an edge)
##
## Negative controls prove the gate can fail for each class.
extends SceneTree

const Walker = preload("res://tests/support/data_graph_walker.gd")

## Named exemptions, never silence (the item gate owns these three).
const ITEM_EXEMPT := {
	"item_soulbind_ticket": "code-only by design: respawn_service and sigil_sink_service spend it",
	"item_tallow_candle": "a light source with no light system to spend it: a door here would invent one",
	"item_event_xp_token": "an event reward token, and no event grants XP tokens yet: the event system owns the door",
}

## Families whose orphan budget this gate owns: every record must be reachable
## by a declared edge, a code site, or a display-name door.
const ORPHAN_FAMILIES := ["loot_tables", "dialogues", "items"]

var _checks: int = 0
var _fails: int = 0

func _init() -> void:
	call_deferred("_run")

func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)

func _finish() -> void:
	print("--- DATA GRAPH WALKER: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)

func _run() -> void:
	var w = Walker.new()
	_check("relations.json parses into a declaration", w.load_declaration())
	if w.families.is_empty():
		_finish()
		return
	_check("declaration is non-vacuous (59 families, 129 edges including 3 path edges)",
		w.families.size() == 59 and w.edges.size() == 129)
	_check("declaration carries 5 baselines", w.baselines.size() == 5)
	w.build_index()
	_check("every declared family loads with no resource errors", w.load_errors.is_empty())
	if not w.load_errors.is_empty():
		print("    load errors: " + str(w.load_errors.slice(0, 8)))
	var total := 0
	for fam in w.records.keys():
		total += (w.records[fam] as Array).size()
	_check("walker loaded records from every scan (non-vacuous)", total > 1000)
	print("    loaded %d records across %d families, %d edges" % [total, w.families.size(), w.edges.size()])

	# --- Dangling references ------------------------------------------------
	var dr: Dictionary = w.dangling_refs()
	var hard: Array = dr["hard"]
	var baselined: Array = dr["baselined"]
	_check("all declared references resolve (%d hard dangling; %d baselined)" % [hard.size(), baselined.size()],
		hard.is_empty() and baselined.size() == 13)
	if not hard.is_empty():
		var sample: Array = []
		for row in hard.slice(0, 8):
			sample.append("%s.%s %s -> %s" % [row["record"], row["field"], row["id"], row["target"]])
		print("    hard dangling: " + str(sample))

	# --- Orphans ------------------------------------------------------------
	var all_orphans: Array = w.orphans(ITEM_EXEMPT)
	var gated_bad: Array = []
	var class_skill_orphans: Array = []
	for o in all_orphans:
		var fam := str(o["family"])
		if ORPHAN_FAMILIES.has(fam):
			gated_bad.append("%s/%s" % [fam, o["id"]])
		elif fam == "skills":
			var rec: Dictionary = w.by_id.get(fam, {}).get(o["id"], {})
			if not rec.is_empty():
				var res: Resource = rec["res"]
				if str(res.get("required_class")) != "":
					class_skill_orphans.append(str(o["id"]))
	_check("no orphan dialogues, loot tables, items, or class-owned skills (of %d edge-less records, %d gated families clean)" % [all_orphans.size(), ORPHAN_FAMILIES.size() + 1],
		gated_bad.is_empty() and class_skill_orphans.is_empty())
	if not gated_bad.is_empty():
		print("    orphan gated records: " + str(gated_bad))
	if not class_skill_orphans.is_empty():
		print("    orphan class-owned skills: " + str(class_skill_orphans))
	print("    orphan records owned by other gates/code: %d" % all_orphans.size())

	# --- Cycles -------------------------------------------------------------
	var cyc: Array = w.cycles()
	_check("declared relation graph is acyclic (%d cycles)" % cyc.size(), cyc.is_empty())
	if not cyc.is_empty():
		print("    cycles: " + str(cyc.slice(0, 6)))

	# --- Schema-field coverage ---------------------------------------------
	var sf: Dictionary = w.schema_field_findings()
	_check("edge fields resolve on schemas (%d bad edges)" % sf["bad_edges"].size(), sf["bad_edges"].is_empty())
	_check("every record references a declared edge (%d uncovered _id fields)" % sf["uncovered"].size(), sf["uncovered"].is_empty())
	_check("every record field is declared on its schema (%d phantom fields)" % sf["phantom"].size(), sf["phantom"].is_empty())
	if not sf["bad_edges"].is_empty():
		print("    bad edges: " + str(sf["bad_edges"].slice(0, 8)))
	if not sf["uncovered"].is_empty():
		print("    uncovered: " + str(sf["uncovered"].slice(0, 8)))
	if not sf["phantom"].is_empty():
		print("    phantom: " + str(sf["phantom"].slice(0, 8)))
	print("    declared edges with no current non-empty value (info): %d" % sf["dead_edges"].size())

	# --- Negative controls: each class of finding can fail ------------------
	var neg = Walker.new()
	neg.load_declaration()
	neg.build_index()
	# 1. A bogus edge field on a declared family is a bad edge and dangles.
	neg.edges.append({"family": "zones", "field": "bogus_id", "kind": "ref", "target": "zones", "required": true})
	var neg_sf: Dictionary = neg.schema_field_findings()
	_check("negative control: an undeclared edge field is flagged",
		not neg_sf["bad_edges"].is_empty())
	# 2. A made-up unreferenced loot table is an orphan.
	neg.records["loot_tables"].append({"id": "loot_probe_walker_orphan", "path": "", "rel": "loot_tables/_probe.tres", "family": "loot_tables", "res": Resource.new()})
	var neg_orph: Array = neg.orphans()
	var saw_orphan := false
	for o in neg_orph:
		if str(o["id"]) == "loot_probe_walker_orphan":
			saw_orphan = true
			break
	_check("negative control: an unreferenced record is flagged as orphan", saw_orphan)
	# 3. A self-referencing id edge on zones closes a relation loop.
	neg.edges.erase({"family": "zones", "field": "bogus_id", "kind": "ref", "target": "zones", "required": true})
	neg.edges.append({"family": "zones", "field": "id", "kind": "ref", "target": "zones", "required": true})
	_check("negative control: a closed relation loop is flagged as a cycle",
		not neg.cycles().is_empty())

	_finish()
