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
#   D. THE DIALOGUE VARIANTS (T114): the weather/sky-event dialogue table
#      pins the speaker count, the line count per weather band and per
#      named sky event, and the AmbienceDriver aurora hook (the aurora band
#      announces aurora_window / kp_gate as named sky events).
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
	"landmark_gloamwood_meadow": "A misty meadow at the edge of the Gloamwood, where thistle boars root in the grass and whisp-moths drift along the treeline.",
	"landmark_gull_island": "The offshore plateau across the Sundered Strait, held by the ferry and reached only by its crossing.",
	"landmark_haven_shore": "The level shore where the village of Haven stands, the first ground every tablet-bearer walks.",
	"landmark_high_tarn": "The high mountain bowl cupped in the Home Ring, where snowmelt gathers and drains low toward the plains.",
	"landmark_home_ring": "The mountain range that rings the homeland, rising from the near slopes to the far wall of peaks -- a band of ridgelines, not a single point.",
	"landmark_novo_concord": "The city strand across the cove from Haven, where the Concord monolith crowns the waterfront.",
	"landmark_sundered_strait": "The channel the barque run crosses between the mainland and Gull Island, where the deep water cuts the crossing.",
}

const FACTION_PINS := {
	"faction_human": "Survivors of the eastern plains, builders and menders who raise their halls against fallen machine limbs. The Alliance means to wake the old network and set it turning again.",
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

## T114 dialogue variant counts: 20 named speakers (15 new this round) on
## 54 rows (25 opening nodes, 29 non-opening nodes reached after a choice).
const VARIANT_TOTAL := 54
const VARIANT_SPEAKERS := 20
const VARIANT_NEW_SPEAKERS := 15
const VARIANT_BAND_COUNTS := {"clear": 1, "cloudy": 17, "rain": 2, "storm": 23, "aurora": 11}
const VARIANT_EVENT_COUNTS := {"storm_pack": 25, "fog_mystery": 17, "aurora_window": 9, "kp_gate": 2, "": 1}
const VARIANT_NEW_SPEAKER_NAMES := [
	"Concord Banker", "Concord Smithy", "Deep Warden", "Haven Jeweler",
	"Haven Tidewright", "Mag", "Master Trainer", "Royal Armorer",
	"Strand Apothecary", "Strand Keeper", "Strand Merchant", "Underdeck Fixer",
	"Village Banker", "Village Smithy", "Warden Trainer",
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
	var bad_rows: Array = []
	for row in variants:
		var spk := str(row.speaker)
		var band := str(row.weather_band)
		var event_id := str(row.weather_event)
		speakers[spk] = true
		band_counts[band] = int(band_counts.get(band, 0)) + 1
		event_counts[event_id] = int(event_counts.get(event_id, 0)) + 1
		if spk == "" or band == "" or str(row.text).strip_edges() == "":
			bad_rows.append(str(row.id))
		if event_id == "" and band != "clear":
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
	_check("every variant row has a speaker, band and non-empty text: %s" % str(bad_rows), bad_rows.is_empty())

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
		drv.free()

	_finish()
