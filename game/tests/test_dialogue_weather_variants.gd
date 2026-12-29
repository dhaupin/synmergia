# test_dialogue_weather_variants.gd - THE WEATHER DIALOGUE RECEIPT (T111):
#
#   A. THE TABLE: DataService loads data/dialogue_variants/ and every row
#      names a real dialogue tree, an in-range node, that node's speaker,
#      and a weather band from weather.gd STATES. The cleaned texts are
#      pinned by id; the no-technology voice and ASCII are enforced.
#   B. THE SEAM: DialogService swaps the spoken line for the matching row
#      when the weather band matches, and leaves the base line, speaker,
#      choices and other nodes alone when it does not.
#   C. THE LIVE READ: AmbienceDriver exposes current_band() from the last
#      resolved state, and DialogService reads it off the live driver
#      when no test override is set.
#
# Receipt-lore: script-mode law -- services are read from root; failures
# name the variant or dialogue id.
extends SceneTree

const WeatherScript = preload("res://core/frame/srv/weather.gd")

var _pass: int = 0
var _fail: int = 0

## The authored variant table, pinned by id. Changing a line updates its pin
## in the same change; adding a line adds a pin.
const PINS := {
	"variant_elder_storm": "A storm is walking down off the ridge, young one. Stay out of the Gloamwood until it passes -- the sky is loud today, and the treeline is listening.",
	"variant_elder_rain": "Come in out of the wet, young one. Haven's roofs are keeping score of every drop, and the Gloamwood drinks deep on a day like this.",
	"variant_elder_cloudy": "The fog has settled low on the Gloamwood this morning. Shapes watch from the treeline when it does -- the Concord says that is when the sky listens closest.",
	"variant_elder_aurora": "Look up before you speak, young one. When the sky writes like this, the Concord's rule is simple: stand still, and read it.",
	"variant_herbalist_rain": "Wet weather brings the spores up. Keep the drying sill shut and mind your breathing on the Gloamwood road.",
	"variant_herbalist_storm": "Hear that wind? The Bloom stirs when the sky turns loud. I have salves for what walks out of the trees after.",
	"variant_ferryman_storm": "Strait's in a mood today. The barque still runs, but I'll not take her past the buoy with the wind in her teeth.",
	"variant_ferryman_cloudy": "Fog on the shoal. I know the channel by the sound of it, but today you keep to the moor pin.",
	"variant_herald_aurora": "The sky is writing. You picked a good hour to stand at the pillar -- look up first, then speak.",
	"variant_merchant_clear": "Sky's clear and the roads are dry. Good day to trade -- take a look around.",
}

const VOICE_FORBIDDEN := ["tech", "magic", "god", "ai ", " sentience", "pvp"]


func _initialize() -> void:
	await process_frame
	await process_frame
	_run()


func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("  PASS " + what)
	else:
		_fail += 1
		print("  FAIL " + what)


func _ascii(s: String) -> bool:
	for i in s.length():
		if s.unicode_at(i) > 127:
			return false
	return true


func _band_names() -> Array:
	var out: Array = []
	for st in WeatherScript.STATES:
		out.append(str(st.get("name", "")))
	return out


func _voice_hits(desc: String) -> Array:
	var low := " " + desc.to_lower() + " "
	var hits: Array = []
	for tok in VOICE_FORBIDDEN:
		if low.find(tok) >= 0:
			hits.append(tok.strip_edges())
	return hits


func _run() -> void:
	var ds = root.get_node_or_null("DataService")
	var dlg = root.get_node_or_null("DialogService")
	_check(ds != null, "DataService autoload present")
	_check(dlg != null, "DialogService autoload present")
	if ds == null or dlg == null:
		_finish()
		return

	# --- A. THE TABLE ---
	var rows: Array = ds.get_all_dialogue_variants()
	_check(rows.size() == PINS.size(), "variant catalog loads (%d rows)" % rows.size())
	var bands := _band_names()
	var bad_fields: Array = []
	var bad_voice: Array = []
	var bad_refs: Array = []
	var pinned_ok: Array = []
	for row in rows:
		var vid := str(row.get("id"))
		if not PINS.has(vid) or str(row.get("text")) != str(PINS[vid]):
			pinned_ok.append(vid)
		var band := str(row.get("weather_band"))
		var tree := str(row.get("dialogue_id"))
		var idx: int = int(row.get("node_index"))
		var spk := str(row.get("speaker"))
		var txt := str(row.get("text"))
		if not bands.has(band):
			bad_fields.append("%s band=%s" % [vid, band])
		if not vid.begins_with("variant_"):
			bad_fields.append("%s id prefix" % vid)
		if txt.strip_edges() == "" or not _ascii(txt):
			bad_fields.append("%s text" % vid)
		var vh: Array = _voice_hits(txt)
		if not vh.is_empty():
			bad_voice.append("%s %s" % [vid, str(vh)])
		var tree_res = dlg.get_dialogue(tree)
		if tree_res == null:
			bad_refs.append("%s -> %s" % [vid, tree])
		else:
			if idx < 0 or idx >= tree_res.nodes.size():
				bad_refs.append("%s node=%d" % [vid, idx])
			else:
				var node: Dictionary = tree_res.get_node(idx)
				if str(node.get("speaker", "")) != spk:
					bad_refs.append("%s speaker=%s (node says %s)" % [vid, spk, str(node.get("speaker", ""))])
		if row.applies_to(band, tree, idx, spk) != true:
			bad_fields.append("%s does not apply to its own key" % vid)
		if row.applies_to("fog", tree, idx, spk) != false:
			bad_fields.append("%s applies to an unknown band" % vid)
	_check(pinned_ok.is_empty(), "every variant text is pinned: %s" % str(pinned_ok))
	_check(bad_fields.is_empty(), "every variant row names a real band/prefix/ASCII text: %s" % str(bad_fields))
	_check(bad_refs.is_empty(), "every variant row resolves its dialogue, node and speaker: %s" % str(bad_refs))
	_check(bad_voice.is_empty(), "every variant line keeps the no-technology voice: %s" % str(bad_voice))

	# --- B. THE SEAM ---
	var swap_bad: Array = []
	for row in rows:
		var vid := str(row.get("id"))
		var band := str(row.get("weather_band"))
		var tree := str(row.get("dialogue_id"))
		var idx: int = int(row.get("node_index"))
		var tree_res = dlg.get_dialogue(tree)
		dlg.set_weather_band_override(band)
		if not dlg.start_dialogue(str(tree_res.npc_id), tree):
			swap_bad.append("%s start failed" % vid)
			continue
		# walk to the pinned node through the real choices/advance path
		var guard: int = 0
		while int(dlg._current_node) < idx and guard < tree_res.nodes.size():
			var moved: Dictionary = dlg.select_choice(0)
			if moved.is_empty():
				dlg.advance()
			guard += 1
		var seen: Dictionary = dlg.get_current_node()
		var base_node: Dictionary = tree_res.get_node(idx)
		if str(seen.get("text", "")) != str(PINS[vid]):
			swap_bad.append("%s text=%s" % [vid, str(seen.get("text", "")).substr(0, 30)])
		if str(seen.get("speaker", "")) != str(base_node.get("speaker", "")):
			swap_bad.append("%s speaker changed" % vid)
		if (seen.get("choices", []) as Array).size() != (base_node.get("choices", []) as Array).size():
			swap_bad.append("%s choices changed" % vid)
		dlg.end_dialogue()
	_check(swap_bad.is_empty(), "every variant swaps the spoken line and keeps speaker/choices: %s" % str(swap_bad))

	# Clear band: no row on the elder's storm line -> base text comes back.
	dlg.set_weather_band_override("clear")
	dlg.start_dialogue("npc_village_elder", "village_elder_greeting")
	var base_first := str(dlg.get_dialogue("village_elder_greeting").get_node(0).get("text", ""))
	var clear_text := str(dlg.get_current_node().get("text", ""))
	_check(clear_text == base_first, "a band with no matching row keeps the authored line")
	_check(clear_text.begins_with("Greetings, young one."), "the elder's base line is the authored greeting")
	# Node 1 has no variant: storm on node 0 does not leak to node 1.
	dlg.set_weather_band_override("storm")
	dlg.end_dialogue()
	dlg.start_dialogue("npc_village_elder", "village_elder_greeting")
	var storm_first := str(dlg.get_current_node().get("text", ""))
	dlg.select_choice(0)
	var second := str(dlg.get_current_node().get("text", ""))
	var base_second := str(dlg.get_dialogue("village_elder_greeting").get_node(1).get("text", ""))
	_check(storm_first == str(PINS["variant_elder_storm"]), "storm swaps the first line")
	_check(second == base_second, "a variant never leaks to another node")
	dlg.end_dialogue()
	# A band mismatch on another tree keeps that tree's own line.
	dlg.set_weather_band_override("aurora")
	dlg.start_dialogue("npc_blacksmith_village", "blacksmith_village_intro")
	var smith_text := str(dlg.get_current_node().get("text", ""))
	var smith_base := str(dlg.get_dialogue("blacksmith_village_intro").get_node(0).get("text", ""))
	_check(smith_text == smith_base, "a tree with no aurora row keeps its authored line")
	dlg.end_dialogue()
	dlg.set_weather_band_override("")

	# --- C. THE LIVE READ ---
	var DriverScript = load("res://entities/ambience_driver.gd")
	var drv = DriverScript.new()
	_check(drv.has_method("current_band"), "AmbienceDriver exposes current_band()")
	_check(drv.has_method("current_state"), "AmbienceDriver exposes current_state()")
	_check(str(drv.current_band()) == "", "a fresh driver has no band yet")
	drv._state = {"name": "rain", "wind": 0.55, "aurora": 0.0, "source": "trad"}
	_check(str(drv.current_band()) == "rain", "driver current_band() reads the resolved state name")
	var copy: Dictionary = drv.current_state()
	copy["name"] = "mutated"
	_check(str(drv.current_band()) == "rain", "current_state() returns a copy")
	# Park the driver under the name DialogService looks for, no override set.
	drv.name = "AmbienceDriver"
	root.add_child(drv)
	dlg.start_dialogue("npc_village_elder", "village_elder_greeting")
	_check(str(dlg.get_current_node().get("text", "")) == str(PINS["variant_elder_rain"]),
		"DialogService reads the live driver band (rain row shown)")
	dlg.end_dialogue()
	drv.queue_free()

	_finish()


func _finish() -> void:
	print("--- DIALOGUE WEATHER VARIANTS: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
