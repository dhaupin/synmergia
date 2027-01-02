# test_world_copy_receipt.gd - THE LORE COPY RECEIPT for the atlas and the
# faction board (T110):
#
#   A. THE PINS: every landmark and faction description that carried
#      mechanics or developer residue reads as player-facing lore now.
#   B. THE RESIDUE LAW: no record in data/landmarks or data/factions carries
#      the tokens this pass removed (code constants, schema words, mechanics
#      copy, "authored", "boot").
#   C. THE VOICE LAW: every description is non-empty, ASCII, and keeps the
#      no-technology voice (no tech, magic, gods, AI, sentience, PvP).
#   D. THE DIALOGUE VARIANTS (T114, T117): the weather/sky-event dialogue
#      table pins the speaker count, the line count per weather band and per
#      named sky event (bloom_stir included), the AmbienceDriver aurora hook
#      and the bloom_stir / kp_gate live routes, and the deeper Herbalist and
#      Deep Warden trees.
#
# Receipt-lore: script-mode law -- the records are read through DataService,
# and failures name the record id.
extends SceneTree

var _fails: int = 0
var _checks: int = 0

## The cleaned descriptions, pinned by id. Changing one of these is a copy
## decision: update the pin in the same change.
const LANDMARK_PINS := {
	"landmark_biome_badlands_arch": "A wind-cut sandstone arch ringed by hoodoo spines in the broken red country beyond the Home Ring, where the wind has worn a way through the stone.",
	"landmark_biome_savanna_totem": "A carved totem pole standing in the open golden grass of the veldt, where the hot savanna holds its ground between the rainforest and the desert.",
	"landmark_biome_taiga_stela": "A carved standing stone on the cold blue-green taiga shoulder of the Home Ring, where the pines grow thin against the snowline.",
	"landmark_biome_swamp_causeway": "A broken timber causeway running out into the low marsh, where reed beds close around a leaning waymarker post and the water stands still on either side.",
	"landmark_gloamwood_meadow": "A misty meadow at the edge of the Gloamwood, where thistle boars root in the grass and whisp-moths drift along the treeline.",
	"landmark_gull_island": "The offshore plateau across the Sundered Strait, reached only by the ferry's crossing.",
	"landmark_haven_shore": "The level landing shore where the village of Haven stands beneath the old hull, the first ground every tablet-bearer walks.",
	"landmark_high_tarn": "The high mountain bowl cupped in the Home Ring, where snowmelt gathers and drains low toward the plains.",
	"landmark_home_ring": "The mountain range that rings the homeland, rising from the near slopes to the far wall of peaks -- a band of ridgelines, not a single point.",
	"landmark_novo_concord": "The city strand across the cove from Haven, where the Concord monolith crowns the waterfront.",
	"landmark_sundered_strait": "The channel between the mainland and Gull Island where the old barque route still keeps its posted schedule.",
}

const FACTION_PINS := {
	"faction_human": "Survivors of the eastern plains, builders and menders who raise their halls against sleeping machine limbs. The Alliance means to wake the old network and set it turning again.",
	"faction_akkan": "The old blood of the dark highlands, who guarded the Convergence gates in the age before the Silence. The Horde keeps its cairn-marks and means to stand guard again.",
	"faction_synthetic": "The Convergence's own people, who woke during the Long Sleep and chose sides. The Collective tends the halls of Nexus Central and asks what the Convergence was for -- to wake a machine is to wake a relative.",
	"faction_neutral": "The unclaimed paths -- those who carry no banner and take no side. They answer to no Alliance, Horde or Collective, and walk the roads as they please.",
}

## Developer and mechanics residue this pass removed from both directories.
const RESIDUE_TOKENS := [
	"LAKE_DROP", "RING_R0", "R1", "R2", "AI agents", "sentien", "PvP",
	"until level", "level 20", "authored", "boot", "build and walk",
	"starter village", "sea tables", "site anchor", "erosion gate",
	"ferry owns", "dry-mid", "ring range", "home-anchored", "safe for new",
	"masters of combat", "peace and prosperity",
]

## The no-technology voice: forbidden words, matched case-insensitively.
const VOICE_FORBIDDEN := ["tech", "magic", "god", "ai ", " sentience"]

## T114/T117/T119/T120/T123/T126/T131/T132/T134/T138 dialogue variant counts:
## 20 named speakers (15 new in T114) on 121 rows (50 opening nodes, 71
## non-opening nodes after a choice). T126 adds 4 lore_zone rows on
## non-opening nodes; T131 adds 3 band-reactive rows (last_band) on
## non-opening nodes; T132 adds 5 more band-reactive rows so every underworld
## and moon band has one; T134 adds 8 second-voice band rows on the Concord
## Herald (node 3), so every band has two reactions on different speakers.
## T138 adds 6 next_unwalked rows on the Deep Warden, Village Elder and
## Concord Herald, on each speaker's new Where should I walk next node
## (non-opening nodes; one some row and one none row each).
## T142 adds 13 rows: Old Brack and Haven Jeweler each gain the Where should
## I walk next node with a some row, a second-walk alternate (visit_ordinal 1)
## and a none row (6 non-opening rows), and five speakers (Deep Warden,
## Village Elder, Concord Herald, Old Brack, Haven Jeweler) gain a
## hint_return "arrived" callback on their opening node -- Old Brack and the
## Jeweler also get a second-walk alternate (7 opening rows).
## T150 adds 9 rows: Mag the Salvor (sundered_salvor_talk node 9) and Haven
## Tidewright (tidewright_fenwick_intro node 5) each gain the Where should I
## walk next node with a some row and a none row (4 non-opening rows), both
## gain a hint_return "arrived" callback on node 0 (2 opening rows), and the
## round 14 three (Deep Warden, Village Elder, Concord Herald) each gain a
## second-talk some alternate (3 non-opening rows).
## T154 adds 12 rows: the four round 19 residents (Moor Keeper, Cairn Watcher,
## Highlands Gateward, High Tarn Stair Keeper) each gain a Where should I walk
## next node with a some row and a none row (8 non-opening rows) and a
## hint_return "arrived" callback on node 0 (4 opening rows).
## T155 adds 15 rows: four new local residents (Haven Hull Keeper,
## Meadowhaven Fieldward, Gloamwood Woodcutter, Wreck Diver) plus the Veldt
## Herder each gain a Where should I walk next node with a some row and a
## none row (10 non-opening rows) and a hint_return "arrived" callback on
## node 0 (5 opening rows).
const VARIANT_TOTAL := 170
const VARIANT_SPEAKERS := 29
const VARIANT_NEW_SPEAKERS := 24
const VARIANT_OPENING_ROWS := 68
const VARIANT_NON_OPENING_ROWS := 102
const VARIANT_BAND_COUNTS := {"clear": 1, "cloudy": 19, "rain": 8, "storm": 35, "aurora": 23, "": 84}
const VARIANT_EVENT_COUNTS := {"storm_pack": 31, "fog_mystery": 19, "aurora_window": 9, "kp_gate": 14, "bloom_stir": 12, "": 85}
## T119 kp_gate depth on the two most-visited speakers (row counts per speaker).
const KP_GATE_ELDER := 6
const KP_GATE_DEEP_WARDEN := 6
## T120 new rows: 3 Herald deed lines and 4 repeat-talk second rows.
const T120_NEW_ROWS := 7
const T120_NEW_ROW_IDS := [
	"variant_herald_deed_hearthstone", "variant_herald_deed_saltwind",
	"variant_herald_deed_pinewatch", "variant_village_banker_storm_b",
	"variant_concord_banker_storm_b", "variant_smithy_storm_b",
	"variant_concord_smithy_fog_b",
]
const T120_HERALD_DEED_ROWS := 3
## T123 new rows: 6 Herald deed rows on the two deeper answer nodes (nodes 1
## and 2) for the three housing plots; total Herald deed rows are 9.
const T123_NEW_ROWS := 6
const T123_NEW_ROW_IDS := [
	"variant_herald_deed_hearthstone_n1", "variant_herald_deed_hearthstone_n2",
	"variant_herald_deed_saltwind_n1", "variant_herald_deed_saltwind_n2",
	"variant_herald_deed_pinewatch_n1", "variant_herald_deed_pinewatch_n2",
]
const T123_HERALD_DEED_ROWS := 9
## Deeper trees: nodes added after the choices lead into more to ask.
const HERBALIST_NODES := 15
const DEEP_WARDEN_NODES := 21
const ELDER_NODES := 11
const MAG_NODES := 12
const BRACK_NODES := 11
const JEWELER_NODES := 6
const TIDEWRIGHT_NODES := 6
const HERALD_NODES := 14
const VILLAGE_BANKER_NODES := 9
const CONCORD_BANKER_NODES := 8
const VILLAGE_SMITHY_NODES := 10
const ARMORY_NODES := 8
const MASTER_TRAINER_NODES := 8
const STRAND_KEEPER_NODES := 10
const VARIANT_NEW_SPEAKER_NAMES := [
	"Cairn Watcher", "Concord Banker", "Concord Smithy", "Deep Warden",
	"Gloamwood Woodcutter", "Haven Hull Keeper", "Haven Jeweler",
	"Haven Tidewright", "High Tarn Stair Keeper", "Highlands Gateward",
	"Mag", "Master Trainer", "Meadowhaven Fieldward", "Moor Keeper",
	"Royal Armorer", "Strand Apothecary", "Strand Keeper", "Strand Merchant",
	"Underdeck Fixer", "Veldt Herder", "Village Banker", "Village Smithy",
	"Warden Trainer", "Wreck Diver",
]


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
	print("--- WORLD COPY RECEIPT: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)


func _ascii(s: String) -> bool:
	for i in s.length():
		if s.unicode_at(i) > 127:
			return false
	return true


func _residue_in(rec_id: String, desc: String) -> Array:
	var hits: Array = []
	for tok in RESIDUE_TOKENS:
		if desc.findn(tok) >= 0:
			hits.append(tok)
	return hits


func _voice_hits(desc: String) -> Array:
	var low := " " + desc.to_lower() + " "
	var hits: Array = []
	for tok in VOICE_FORBIDDEN:
		if low.find(tok) >= 0:
			hits.append(tok.strip_edges())
	return hits


func _run() -> void:
	var ds = root.get_node_or_null("DataService")
	_check("DataService autoload present", ds != null)
	if ds == null:
		_finish()
		return

	ds.load_all_data()
	ds.load_landmarks()
	ds.load_factions()

	var landmarks: Array = ds.get_all_landmarks()
	var factions: Array = ds.get_all_factions()
	_check("landmark catalog loads (%d)" % landmarks.size(), landmarks.size() >= LANDMARK_PINS.size())
	_check("faction catalog loads (%d)" % factions.size(), factions.size() == FACTION_PINS.size())

	# A. The pins: the cleaned descriptions are exact.
	for lid in LANDMARK_PINS:
		var lm = ds.get_landmark(lid)
		_check("%s description pinned" % lid,
			lm != null and lm.description == LANDMARK_PINS[lid])
	for fid in FACTION_PINS:
		var fac = ds.get_faction(fid)
		_check("%s description pinned" % fid,
			fac != null and fac.description == FACTION_PINS[fid])

	# B + C. Residue and voice law over every record in both directories.
	var bad_residue: Array = []
	var bad_voice: Array = []
	var bad_copy: Array = []
	for lm in landmarks:
		var d: String = str(lm.description)
		if d.strip_edges() == "" or not _ascii(d):
			bad_copy.append(lm.id)
		var rh: Array = _residue_in(lm.id, d)
		if not rh.is_empty():
			bad_residue.append("%s %s" % [lm.id, str(rh)])
		var vh: Array = _voice_hits(d)
		if not vh.is_empty():
			bad_voice.append("%s %s" % [lm.id, str(vh)])
	for fac in factions:
		var d2: String = str(fac.description)
		if d2.strip_edges() == "" or not _ascii(d2):
			bad_copy.append(fac.id)
		var rh2: Array = _residue_in(fac.id, d2)
		if not rh2.is_empty():
			bad_residue.append("%s %s" % [fac.id, str(rh2)])
		var vh2: Array = _voice_hits(d2)
		if not vh2.is_empty():
			bad_voice.append("%s %s" % [fac.id, str(vh2)])

	_check("no landmark or faction description carries removed residue: %s" % str(bad_residue),
		bad_residue.is_empty())
	_check("every description keeps the no-technology voice: %s" % str(bad_voice),
		bad_voice.is_empty())
	_check("every description is non-empty ASCII: %s" % str(bad_copy),
		bad_copy.is_empty())

	# D. The dialogue variant table: speakers, counts per band and named event,
	# and the aurora hook in the ambience driver.
	var variants: Array = ds.get_all_dialogue_variants()
	_check("dialogue variant catalog loads (%d rows)" % variants.size(), variants.size() == VARIANT_TOTAL)
	var speakers := {}
	var band_counts := {}
	var event_counts := {}
	var opening_rows := 0
	var non_opening_rows := 0
	var bad_rows: Array = []
	for row in variants:
		var spk := str(row.speaker)
		var band := str(row.weather_band)
		var event_id := str(row.weather_event)
		var idx: int = int(row.node_index)
		speakers[spk] = true
		band_counts[band] = int(band_counts.get(band, 0)) + 1
		event_counts[event_id] = int(event_counts.get(event_id, 0)) + 1
		if idx == 0:
			opening_rows += 1
		elif idx > 0:
			non_opening_rows += 1
		var deed_plot := str(row.deed_plot)
		var lore_zone := str(row.get("lore_zone"))
		var last_band := str(row.get("last_band"))
		var next_unwalked := str(row.get("next_unwalked"))
		var hint_return := str(row.get("hint_return"))
		if spk == "" or str(row.text).strip_edges() == "" or (band == "" and deed_plot == "" and lore_zone == "" and last_band == "" and next_unwalked == "" and hint_return == ""):
			bad_rows.append(str(row.id))
		if event_id == "" and band != "" and band != "clear" and deed_plot == "":
			bad_rows.append("%s missing named event" % str(row.id))
	_check("variant table names %d distinct speakers" % VARIANT_SPEAKERS, speakers.size() == VARIANT_SPEAKERS)
	var missing_new: Array = []
	for nm in VARIANT_NEW_SPEAKER_NAMES:
		if not speakers.has(nm):
			missing_new.append(nm)
	_check("new speaker count is %d (all named)" % VARIANT_NEW_SPEAKERS,
		VARIANT_NEW_SPEAKER_NAMES.size() == VARIANT_NEW_SPEAKERS and missing_new.is_empty())
	_check("line count per weather band is pinned: %s" % str(band_counts), band_counts == VARIANT_BAND_COUNTS)
	_check("line count per named sky event is pinned: %s" % str(event_counts), event_counts == VARIANT_EVENT_COUNTS)
	_check("opening/non-opening row split is pinned (%d/%d)" % [VARIANT_OPENING_ROWS, VARIANT_NON_OPENING_ROWS],
		opening_rows == VARIANT_OPENING_ROWS and non_opening_rows == VARIANT_NON_OPENING_ROWS)
	_check("every variant row has a speaker, condition and non-empty text: %s" % str(bad_rows), bad_rows.is_empty())
	var present_ids := {}
	var herald_deed_rows := 0
	for row in variants:
		present_ids[str(row.id)] = true
		if str(row.speaker) == "Concord Herald" and str(row.deed_plot) != "":
			herald_deed_rows += 1
	var missing_t120: Array = []
	for rid in T120_NEW_ROW_IDS:
		if not present_ids.has(rid):
			missing_t120.append(rid)
	_check("T120 adds %d rows (%d Herald deed rows): %s" % [T120_NEW_ROWS, T120_HERALD_DEED_ROWS, str(missing_t120)],
		T120_NEW_ROW_IDS.size() == T120_NEW_ROWS and missing_t120.is_empty()
			and herald_deed_rows == T123_HERALD_DEED_ROWS)
	var missing_t123: Array = []
	for rid in T123_NEW_ROW_IDS:
		if not present_ids.has(rid):
			missing_t123.append(rid)
	_check("T123 adds %d Herald deep deed rows (%d total): %s" % [T123_NEW_ROWS, T123_HERALD_DEED_ROWS, str(missing_t123)],
		T123_NEW_ROW_IDS.size() == T123_NEW_ROWS and missing_t123.is_empty())

	# The deeper trees: Herbalist and Deep Warden (T117), then the three
	# short trees (T119), then the two banks and the village smithy (T120).
	var dlg_svc = root.get_node_or_null("DialogService")
	var herb = dlg_svc.get_dialogue("village_herbalist_intro") if dlg_svc != null else null
	var warden = dlg_svc.get_dialogue("deep_warden_greeting") if dlg_svc != null else null
	var elder = dlg_svc.get_dialogue("village_elder_greeting") if dlg_svc != null else null
	var mag = dlg_svc.get_dialogue("sundered_salvor_talk") if dlg_svc != null else null
	var brack = dlg_svc.get_dialogue("sundered_ferry_talk") if dlg_svc != null else null
	var jeweler = dlg_svc.get_dialogue("jeweler_haven_intro") if dlg_svc != null else null
	var tidewright = dlg_svc.get_dialogue("tidewright_fenwick_intro") if dlg_svc != null else null
	var herald = dlg_svc.get_dialogue("concord_herald_intro") if dlg_svc != null else null
	var vbank = dlg_svc.get_dialogue("village_banker_intro") if dlg_svc != null else null
	var cbank = dlg_svc.get_dialogue("concord_banker_intro") if dlg_svc != null else null
	var vsmith = dlg_svc.get_dialogue("blacksmith_village_intro") if dlg_svc != null else null
	var armory = dlg_svc.get_dialogue("armory_capital_intro") if dlg_svc != null else null
	var trainer = dlg_svc.get_dialogue("master_trainer_intro") if dlg_svc != null else null
	var keeper = dlg_svc.get_dialogue("strand_keeper_greeting") if dlg_svc != null else null
	_check("Herbalist tree has %d nodes" % HERBALIST_NODES, herb != null and herb.nodes.size() == HERBALIST_NODES)
	_check("Deep Warden tree has %d nodes" % DEEP_WARDEN_NODES, warden != null and warden.nodes.size() == DEEP_WARDEN_NODES)
	_check("Village Elder tree has %d nodes" % ELDER_NODES, elder != null and elder.nodes.size() == ELDER_NODES)
	_check("Mag tree has %d nodes" % MAG_NODES, mag != null and mag.nodes.size() == MAG_NODES)
	_check("Old Brack tree has %d nodes" % BRACK_NODES, brack != null and brack.nodes.size() == BRACK_NODES)
	_check("Haven Jeweler tree has %d nodes" % JEWELER_NODES, jeweler != null and jeweler.nodes.size() == JEWELER_NODES)
	_check("Haven Tidewright tree has %d nodes" % TIDEWRIGHT_NODES, tidewright != null and tidewright.nodes.size() == TIDEWRIGHT_NODES)
	_check("Concord Herald tree has %d nodes" % HERALD_NODES, herald != null and herald.nodes.size() == HERALD_NODES)
	_check("Village Banker tree has %d nodes" % VILLAGE_BANKER_NODES, vbank != null and vbank.nodes.size() == VILLAGE_BANKER_NODES)
	_check("Concord Banker tree has %d nodes" % CONCORD_BANKER_NODES, cbank != null and cbank.nodes.size() == CONCORD_BANKER_NODES)
	_check("Village Smithy tree has %d nodes" % VILLAGE_SMITHY_NODES, vsmith != null and vsmith.nodes.size() == VILLAGE_SMITHY_NODES)
	_check("Armory tree has %d nodes" % ARMORY_NODES, armory != null and armory.nodes.size() == ARMORY_NODES)
	_check("Master Trainer tree has %d nodes" % MASTER_TRAINER_NODES, trainer != null and trainer.nodes.size() == MASTER_TRAINER_NODES)
	_check("Strand Keeper tree has %d nodes" % STRAND_KEEPER_NODES, keeper != null and keeper.nodes.size() == STRAND_KEEPER_NODES)
	var kp_elder := 0
	var kp_warden := 0
	for row in variants:
		if str(row.weather_event) == "kp_gate":
			if str(row.speaker) == "Village Elder":
				kp_elder += 1
			elif str(row.speaker) == "Deep Warden":
				kp_warden += 1
	_check("Village Elder has %d kp_gate rows" % KP_GATE_ELDER, kp_elder == KP_GATE_ELDER)
	_check("Deep Warden has %d kp_gate rows" % KP_GATE_DEEP_WARDEN, kp_warden == KP_GATE_DEEP_WARDEN)

	# The aurora hook: the driver names the aurora as a sky event.
	var driver_script = load("res://entities/ambience_driver.gd")
	var drv = driver_script.new() if driver_script != null else null
	_check("AmbienceDriver loads for the aurora hook", drv != null)
	if drv != null:
		var fired: Array = []
		if drv.has_signal("sky_event_changed"):
			drv.sky_event_changed.connect(func(ev): fired.append(str(ev)))
		drv._state = {"name": "aurora", "wind": 0.25, "aurora": 0.5, "source": "cosmic"}
		drv._publish_sky_event(drv._state)
		_check("aurora band publishes aurora_window as a named sky event",
			drv.current_sky_event() == "aurora_window" and fired == ["aurora_window"])
		_check("aurora hook exposes the event list", drv.current_sky_events() == ["aurora_window"])
		drv._state = {"name": "aurora", "wind": 0.25, "aurora": 1.0, "source": "cosmic"}
		drv._publish_sky_event(drv._state)
		_check("full aurora also names kp_gate",
			drv.current_sky_events().has("aurora_window") and drv.current_sky_events().has("kp_gate"))
		drv._state = {"name": "rain", "wind": 0.55, "aurora": 0.0, "source": "trad"}
		drv._publish_sky_event(drv._state)
		_check("rain names storm_pack and leaves the aurora event",
			drv.current_sky_event() == "storm_pack" and fired.has("storm_pack"))
		# T117 live routes: bloom_stir from the warm-season rain/storm condition
		# and kp_gate from the AURORA_BAND event layer (any state at full aurora).
		drv._state = {"name": "rain", "wind": 0.55, "aurora": 0.0, "source": "trad"}
		drv._last_lat = 45.0
		drv._last_day = 90.0  # northern midsummer
		drv._publish_sky_event(drv._state)
		_check("warm-season rain names bloom_stir beside storm_pack",
			drv.current_sky_events() == ["bloom_stir", "storm_pack"])
		_check("bloom_stir logs its named line",
			drv.last_announced_lines().has(drv.sky_event_log_line("bloom_stir"))
			and drv.sky_event_log_line("bloom_stir").contains("named sky event -> bloom_stir"))
		drv._last_day = 270.0  # northern midwinter
		drv._state = {"name": "rain", "wind": 0.55, "aurora": 0.0, "source": "trad"}
		drv._sky_events = []
		drv._publish_sky_event(drv._state)
		_check("cold-season rain does not name bloom_stir",
			not drv.current_sky_events().has("bloom_stir"))
		drv._last_day = 90.0
		drv._state = {"name": "storm", "wind": 0.85, "aurora": 1.0, "source": "cosmic"}
		drv._sky_events = []
		drv._publish_sky_event(drv._state)
		_check("full aurora on a tempest storm names kp_gate at the event layer",
			drv.current_sky_events().has("kp_gate") and drv.current_sky_events().has("aurora_window"))
		_check("kp_gate logs its named line",
			drv.last_announced_lines().has(drv.sky_event_log_line("kp_gate"))
			and drv.sky_event_log_line("kp_gate").contains("named sky event -> kp_gate"))
		drv.free()
	# kp_gate reaches the event layer through the shared firing path.
	var we_script = load("res://core/services/weather_event_service.gd")
	var we = we_script.new() if we_script != null else null
	_check("WeatherEventService exposes on_sky_event for the kp_gate event layer",
		we != null and we.has_method("on_sky_event"))
	if we != null:
		root.add_child(we)
		_check("kp_gate fires through on_sky_event at the event layer",
			bool(we.on_sky_event("kp_gate", {"name": "storm", "aurora": 1.0, "source": "cosmic"})))
		if we.has_method("_close_expired_aurora_windows"):
			for mid in we._aurora_open.keys():
				we._aurora_open[mid] = 0
			we._close_expired_aurora_windows()
		we.free()

	_finish()
