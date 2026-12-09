## test_bench_boot_law - a 100 m boot is a NAMED world, and the bench is a
## world record, not a pair of numbers copied into a probe.
##
## The round-32 gap: "`test_seat_frame` and other bench probes still boot the
## natural paving, so their bench numbers are unchanged." Measured before this
## gate: the shared boot helper (`tests/support/globe_boot.gd`) set only the
## project radius, so the globe's `_world_data()` fell back to `main` and every
## 100 m live test ran the NATURAL law while calling the place a bench. The one
## probe that got the paving (`probe_starter_village`) did it by hand-setting a
## meta, which is a second boot recipe -- not a law.
##
## Legs:
##   1 RECORD   the bench world record loads, is DEV_ONLY, authors radius 100 m
##              and its paving (1.10 rad blend / 0.66 rad fully flat) -- read
##              from `data/worlds/world_bench.tres`, never copied into a test
##   2 REFUSAL  a boot naming a world with no record is REFUSED by name, before
##              any scene enters the tree (no silent natural-ground bench)
##   3 PAVING   the helper's bench boot installs the record's paving before the
##              waves: the measured fully-flat width is the authored 66.0 m,
##              and it is NOT the natural law's width at the same radius
##   4 VILLAGE  on that boot the plaza frame stands WHOLE (4 of 4 built, 0
##              refused) -- the paving a probe reads is the paving the frame
##              stands on
##   5 NATURAL  with the paving cleared the same accessor answers the natural
##              width again (the documented no-world state a bench is measured
##              against)
##
## Run headless:
##
##   sh ./scripts/godot_test_runner.sh test_bench_boot_law -j 1
##
## Exit 0 = every leg holds.
extends SceneTree

const BOOT_HELPER := "res://tests/support/globe_boot.gd"
const BENCH_WORLD_PATH := "res://data/worlds/world_bench.tres"
const BENCH_WORLD_ID := "bench"
const BENCH_PAVING_M := 66.0

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	var boot = load(BOOT_HELPER)
	if not _assert(boot != null, "the shared globe-boot helper loads (%s)" % BOOT_HELPER):
		_finish()
		return
	var wd = load(BENCH_WORLD_PATH)
	if not _assert(wd != null, "the bench world record loads (%s)" % BENCH_WORLD_PATH):
		_finish()
		return

	# ---- 1. RECORD -------------------------------------------------------
	var WD = load("res://core/schemas/world_data.gd")
	_assert(str(wd.id) == BENCH_WORLD_ID, "the record's own id is '%s' (%s)" % [BENCH_WORLD_ID, str(wd.id)])
	_assert(int(wd.offline) == WD.OfflineState.DEV_ONLY,
		"the bench is DEV_ONLY (no player path reaches it)")
	_assert(absf(float(wd.radius_m) - 100.0) < 0.001,
		"the bench authors its radius (%.2f m)" % float(wd.radius_m))
	_assert(absf(float(wd.plaza_flat_ang) - 1.10) < 0.0001
		and absf(float(wd.plaza_flat_full_ang) - 0.66) < 0.0001,
		"the bench authors its paving (%.2f rad blend / %.2f rad fully flat)" % [
			float(wd.plaza_flat_ang), float(wd.plaza_flat_full_ang)])

	# ---- 2. REFUSAL ------------------------------------------------------
	var nothing = await boot.boot(self, 100.0, "world_that_is_not")
	_assert(nothing == null,
		"a boot naming a world with no record is REFUSED (no scene entered the tree)")

	# ---- 3. PAVING -------------------------------------------------------
	# THE PRE-FIX STATE, BY NAME: a 100 m boot with NO world record is the
	# natural shell. Before this round that was what every probe got while
	# calling the place a bench; now it is the documented empty id.
	var shell = await boot.boot(self, 100.0)
	if _assert(shell != null, "a 100 m boot with no world record still boots (the natural shell)"):
		var shell_paving: float = boot.paving_flat_m(shell)
		_assert(boot.world_id(shell) == "",
			"an unnamed boot reports no world id (%s)" % boot.world_id(shell))
		_assert(shell_paving < 5.0,
			"an unnamed 100 m boot is on the natural law, not a 66 m paving (%.2f m)" % shell_paving)
		await boot.teardown(shell, self)
	# One real boot. The helper sets the world identity BEFORE the scene enters
	# the tree, so the globe's own `_world_data()` install is the one that paves
	# the ground -- this number is the end-to-end proof of that ordering.
	var globe = await boot.boot(self, 100.0, BENCH_WORLD_ID)
	if not _assert(globe != null, "the bench boots through the helper"):
		_finish()
		return
	_assert(boot.world_id(globe) == BENCH_WORLD_ID,
		"the boot reports the world it booted (%s)" % boot.world_id(globe))
	var paving: float = boot.paving_flat_m(globe)
	var natural: float = boot.natural_flat_m(globe)
	_assert(absf(paving - BENCH_PAVING_M) <= 0.5,
		"the bench boot carries the authored paving (%.2f m fully flat, record says %.1f m)" % [
			paving, float(wd.plaza_flat_full_ang) * float(wd.radius_m)])
	_assert(paving > natural + 10.0,
		"the bench's paving is NOT the natural law at the same radius (%.2f m vs %.2f m)" % [
			paving, natural])

	# ---- 4. VILLAGE ------------------------------------------------------
	var world_root = boot.world_root(globe)
	var village: Node = world_root.get_node_or_null("StarterVillage") if world_root != null else null
	if _assert(village != null, "the plaza frame booted under the bench's world_root"):
		var report: Dictionary = village.get_meta("village_frames", {})
		var built: Array = report.get("built", [])
		var refused: Array = report.get("refused", [])
		_assert(built.size() == 4 and refused.is_empty(),
			"the frame stands WHOLE on the paved bench (4 of 4 built, refused %s)" % str(refused))

	# ---- 5. NATURAL ------------------------------------------------------
	# The documented no-world state. A probe that boots like this is on the
	# natural shell BY NAME (world_id ""), never on a bench it did not author.
	boot.clear_paving()
	var cleared: float = boot.paving_flat_m(globe)
	_assert(absf(cleared - natural) <= 0.5,
		"with the paving cleared the accessor answers the natural width (%.2f m)" % cleared)

	await boot.teardown(globe, self)
	_finish()


func _assert(cond: bool, label: String) -> bool:
	if cond:
		_pass += 1
		print("  PASS " + label)
	else:
		_fail += 1
		print("  FAIL " + label)
	return cond


func _finish() -> void:
	print("[test_bench_boot_law] %d passed, %d failed" % [_pass, _fail])
	if _pass + _fail == 0:
		print("   FAIL  the gate ran no checks")
		quit(2)
		return
	quit(0 if _fail == 0 else 1)
