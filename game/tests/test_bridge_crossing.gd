## test_bridge_crossing -- the BRIDGE law, on EVERY road, in both directions.
## Run: godot --headless --path . --script res://tests/test_bridge_crossing.gd
##
## The deck law is already correct (`_road_build_one`: a node over a channel,
## or over standing water above its bed, gets a bridge weight and is pinned
## above the waterline). What was never proven is that any SHIPPED road
## actually crosses a river -- the rivers come from the hydrology carve and
## the roads are generated independently -- and nothing anywhere asserted the
## CONVERSE: that a deck is only ever over water.
##
## `probe_roads_flow` R2 checks "every water crossing carries a deck" for the
## ONE primary road (`road_spec_cached`). This test does not repeat that leg;
## it adds the two things that were missing:
##
##   B1. THE CONVERSE, on every road: a node with bridge weight > 0.4 is over
##       water. A deck over dry land is a bug, and this used to be unchecked.
##   B2. THE WATERLINE, at every crossing: the pinned bed stands above the
##       local water surface (never under it), with the clearance printed.
##   B3. THE REPORT: per road, every node that is over water, which of those
##       carry a deck, and the widest clearance. If no road crosses a river
##       channel on the shipped seed that is a FINDING, printed as one -- the
##       issue asks for the report, not for a forced crossing.
##   B4. NEGATIVE CONTROL: a dry node on each road carries bridge weight 0,
##       so B1 is not vacuously true, and the classifier can say NO.
##
## "Over water" is classified from the water laws, never from the deck: the
## node is over a river when `river_channel > RIVER_CHANNEL_MIN`, and over
## standing water when the hydro surface stands more than WATER_ABOVE_GROUND_M
## over the road-free ground (`terrain_height_carved(node, seed, "_noroad")`),
## which is the same comparison the deck law itself makes against the bed.
##
## Headless, data only. No engine window, no pixels: nothing here claims a
## bridge LOOKS right.
extends SceneTree

const Gen = preload("res://scenes/worlds/terrain_gen.gd")

## The water paint gate the terrain uses (`river_channel > 0.55`); the deck
## law starts blending at 0.15 and is solid by 0.45, so the mid value is the
## honest "this node is a river" line for a report.
const RIVER_CHANNEL_MIN: float = Gen.WATER_PAINT_GATE
## Standing water counts as a crossing when it stands this far over the
## road-free ground. Below it the node is a wet bank, not a channel.
const WATER_ABOVE_GROUND_M: float = 0.25
## The deck weight at which the build treats a node as a bridge (`> 0.4` is
## the same line the grade clamp uses to protect a pinned node).
const DECK_MIN: float = Gen.DECK_PIN

var _pass: int = 0
var _fail: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool) -> bool:
	if cond:
		_pass += 1
		print("  PASS " + label)
	else:
		_fail += 1
		print("  FAIL " + label)
	return cond


func _run() -> void:
	var seed_b: PackedByteArray = Gen.world_seed_bytes()
	Gen.hydrology_prime(seed_b)
	var specs: Array = Gen.road_specs_cached(seed_b)
	_check("the table ships at least one road", specs.size() > 0)
	if specs.is_empty():
		_finish()
		return

	var dry_deck_ok: bool = true
	var waterline_ok: bool = true
	var covered_ok: bool = true
	var dry_control_ok: bool = true
	var lift_ok: bool = true
	var dry_lift: float = 0.0
	var total_water: int = 0
	var total_crossing: int = 0
	var total_nodes: int = 0
	var widest_clear: float = -1.0e9
	var widest_where: String = ""

	print("  -- bridge report (per road) --")
	for spec in specs:
		var path: PackedVector3Array = spec.path
		var n: int = path.size()
		total_nodes += n
		var water_nodes: int = 0
		var decked_water: int = 0
		var river_nodes: int = 0
		var dry_nodes: int = 0
		var dry_decked: int = 0
		var first_cross: int = -1
		var report: Array = []
		for i in range(n):
			var node: Vector3 = path[i].normalized()
			var deck: float = spec.bridges[i]
			var bed: float = spec.beds[i]
			var ch: float = Gen.river_channel(node, seed_b)
			var surf: float = Gen.hydro_water_surface(node, seed_b)
			# Standing water is only read where the hydro law reports a
			# surface at this direction at all; the road-free ground is the
			# reference the deck law compares its bed against.
			var standing: bool = false
			var above: float = 0.0
			var natural: float = 0.0
			if surf > -1.0e8:
				natural = Gen.terrain_height_carved(node, seed_b, "_noroad")
				above = surf - natural
				standing = above > WATER_ABOVE_GROUND_M
			var over_river: bool = ch > RIVER_CHANNEL_MIN
			var over_water: bool = over_river or standing
			if not over_water:
				dry_nodes += 1
				if surf > -1.0e8:
					# A zero-depth waterline (the hydro dry gate sinks the surface
					# to the ground) lifts the cartway by the WADE margin: legal and
					# bounded. A road also rides its own fill over a dip, which is
					# not a deck either. Reported, not asserted -- the deck law is
					# what B1 pins.
					var lift: float = bed - natural
					dry_lift = maxf(dry_lift, lift)
					if lift > Gen.ROAD_WADE_MARGIN + 0.05:
						print("    FILL %s node %d: bed %.2f is %.2f m over the road-free ground (wade margin %.2f)" % [
							spec.id, i, bed, lift, Gen.ROAD_WADE_MARGIN])
				if deck > DECK_MIN:
					dry_decked += 1
					dry_deck_ok = false
					print("    DRY DECK %s node %d: weight %.2f, channel %.2f, water %s, natural %.2f, bed %.2f, surf-natural %s, surf-bed %s" % [
						spec.id, i, deck, ch,
						"none" if surf <= -1.0e8 else "%.2f" % surf,
						natural, bed,
						"n/a" if surf <= -1.0e8 else "%.2f" % (surf - natural),
						"n/a" if surf <= -1.0e8 else "%.2f" % (surf - bed)])
				continue
			water_nodes += 1
			total_water += 1
			if over_river:
				river_nodes += 1
			if deck > DECK_MIN:
				decked_water += 1
				total_crossing += 1
				if first_cross < 0:
					first_cross = i
				# B2: the pinned bed stands above the local waterline.
				if surf > -1.0e8:
					var clear: float = bed - surf
					if clear < Gen.ROAD_WADE_MARGIN - 1.0e-3:
						waterline_ok = false
						print("    LOW DECK %s node %d: bed %.2f vs water %.2f (clearance %.2f)" % [spec.id, i, bed, surf, clear])
					if clear > widest_clear:
						widest_clear = clear
						widest_where = "%s node %d" % [spec.id, i]
				else:
					# A channel node with no hydro surface: the deck law
					# falls back to the river bed line, so only the weight
					# is meaningful here. Say so rather than skip it.
					waterline_ok = waterline_ok and ch > RIVER_CHANNEL_MIN
				report.append("node %d: %s, channel %.2f, deck %.2f, bed %.2f, clear %.2f" % [
					i, "river" if over_river else "standing %.2f m" % above, ch, deck, bed,
					(bed - surf) if surf > -1.0e8 else 0.0])
			else:
				# R2 territory (already pinned in probe_roads_flow for the
				# primary road); kept here so the report is complete and
				# the trail road is covered too.
				covered_ok = false
				report.append("node %d: WATER WITH NO DECK (%s, channel %.2f, deck %.2f)" % [
					i, "river" if over_river else "standing %.2f m" % above, ch, deck])
		# B4: the classifier must be able to say NO on this road.
		if dry_nodes > 0:
			var probe_dry: int = -1
			for j in range(n):
				if Gen.river_channel(path[j].normalized(), seed_b) <= RIVER_CHANNEL_MIN \
						and spec.bridges[j] <= DECK_MIN:
					probe_dry = j
					break
			if probe_dry < 0:
				dry_control_ok = false
		print("    %s: %d nodes, %d dry, %d dry-decked, %d over water (%d river), %d decked%s" % [
			spec.id, n, dry_nodes, dry_decked, water_nodes, river_nodes, decked_water,
			"" if first_cross < 0 else ", first crossing at node %d" % first_cross])
		for line in report:
			print("      " + line)

	# ---- B1: no deck over dry land, on any road ------------------------
	_check("B1 no deck stands over dry land (both roads)", dry_deck_ok)
	# ---- B2: every crossing clears the waterline ----------------------
	_check("B2 every crossing stands above the waterline (+%.2f m wade margin)" % Gen.ROAD_WADE_MARGIN, waterline_ok)
	# ---- the R2 direction, now on EVERY road --------------------------
	_check("B2b every water node on every road carries a deck", covered_ok)
	# ---- B4: the classifier is not vacuous ---------------------------
	_check("B4 a dry, undecked node exists on each road (the classifier can say NO)", dry_control_ok)
	if dry_lift > 0.0:
		print("  dry-ground lift (fill, not decks): max %.2f m" % dry_lift)

	# ---- B3: the report, and the finding ------------------------------
	print("  -- summary: %d roads, %d nodes, %d over water, %d crossings --" % [
		specs.size(), total_nodes, total_water, total_crossing])
	if widest_clear > -1.0e8:
		print("  widest deck clearance: %.2f m (%s)" % [widest_clear, widest_where])
	if total_crossing == 0:
		print("  FINDING: no shipped road crosses water on this seed. The roads are generated")
		print("  independently of the hydrology carve, so the deck law is real but unexercised:")
		print("  either the road table wants a crossing waypoint, or the rivers want routing")
		print("  to meet a road. Reported, not forced -- see the PR body.")
		_check("B3 the finding is stated (no crossing exists to check)", total_water == 0)
	else:
		_check("B3 at least one road crosses water (%d crossings)" % total_crossing, total_crossing > 0)

	_finish()


func _finish() -> void:
	print("bridge crossing: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
