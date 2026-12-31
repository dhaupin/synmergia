#!/bin/sh
# mesh_soak_ci.sh -- CI short soak + wide mesh rungs (T148-SYN-12RGA,
# extended in T151-SYN-16B6T).
#
# Runs scripts/mesh_scale_harness.sh sequentially (the runner has a fixed CPU
# and memory budget, so the rungs do not overlap) and summarizes each run's
# logs with scripts/mesh_soak_summary.py:
#   1. 6 shards x 100 clients = 600 clients @ 600 events/s, CHURN=1,
#      SECONDS=${SOAK_SECONDS:-60} (short version of the 30 min soak);
#   2. stalled host: 6 x 100, CHURN=1, STALL_MS=250 freeze of the coordinator
#      and shard_2, SECONDS=${STALL_SECONDS:-12}. Gated by the harness's
#      stall checks (0 drops, 0 guest failures, stall seen, no recovery
#      burst); the soak summary parser is not run on this rung because a
#      freeze inside a tick legitimately makes that one tick exceed 50 ms.
#   3. 10 shards x 60 clients = 600 clients @ 600 events/s, CHURN=1,
#      SECONDS=${WIDE_SECONDS:-12}, SHARDS_PER_PROCESS=${PACK_WIDE_SPP:-5}
#      (round 9: 2 shard processes);
#   4. 20 shards x 30 clients = 600 clients @ 600 events/s, CHURN=1,
#      SECONDS=${WIDE_SECONDS:-12}, SHARDS_PER_PROCESS=${PACK_WIDE_SPP:-5}
#      (round 9: 4 shard processes);
#   5. 10 shards x 100 clients = 1,000 clients @ 1,000 events/s, CHURN=1,
#      SECONDS=${WIDE_SECONDS:-12} (scale round 8);
#   6. hard stalls (round 9): 3 x 500 ms freezes of coordinator + two shards
#      at 10 x 100 (18 s, unpacked) and 20 x 30 (18 s, packed wide layout
#      with STALL_SHARD_INDEXES=2,7 freezing two shard processes);
#   7. 10 x 100 = 1,000 clients @ 1,000 events/s (WIDE_SECONDS);
#   8. production shard profile (round 10): 6 x 100, CHURN=1,
#      SECONDS=${PROD_SECONDS:-12}, running the real production game
#      transport autoloads through the staged mesh shard boot profile
#      (scripts/mesh_prod_shard_project.sh) and summarizing RSS drift.
#   9. cross-shard routing at the full 5,000-client target (round 11):
#      25 x 100 = 2,500 and 50 x 100 = 5,000 clients @ 5,000 events/s,
#      CHURN=1, SECONDS=${SCALE_SECONDS:-15}, packed ${PACK_SCALE_SPP:-5}
#      logical shards per process (5 and 10 shard processes). Each logical
#      shard keeps the 50 ms tick budget including routed sends, and the same
#      gates apply (0 dropped, 0 join failures, shard p99 < 50 ms, 0 pending
#      at exit, coordinator 0-over, RSS drift). Packed, not 50 unpacked
#      processes: 50 Godot processes + a guest oversubscribe a 4-core runner,
#      which starves the coordinator (round 11 report, measured).
#  10. cross-shard CORRECTNESS probe (round 12): scripts/mesh_order_probe.sh
#      proves per-pair ordered, lossless, duplicate-free delivery across shards
#      (2-shard), identical to the single-shard control, and order kept across
#      a 500 ms stall. 3 small deterministic rungs, ~3 min, fits CI.
#  11. 100 x 100 = 10,000 clients (round 12), MANUAL (RUN_SCALE100=0). On a
#      4-core runner it reaches 10,000 clients with every tick under 50 ms but
#      only ~3,200 events/s, so the event-rate gate reports the ceiling rather
#      than passing; it is a diagnostic, not a CI gate.
# Set RUN_WIDE=0 to skip the wide rungs, RUN_STALL=0 to skip the stall rungs,
# RUN_10X100=0 to skip the 1,000-client rung, RUN_PROD=0 to skip the
# production shard rung, RUN_SCALE50=0 to skip the 5,000-client rungs,
# RUN_ORDER=0 to skip the cross-shard ordering probe.
# Logs live in a fresh mktemp dir and are removed on success; on failure the
# path is printed for inspection.
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
if ! command -v godot >/dev/null 2>&1 && [ -x "$HOME/.local/bin/godot" ]; then
	PATH="$HOME/.local/bin:$PATH"
	export PATH
fi
SOAK_SECONDS=${SOAK_SECONDS:-60}
STALL_SECONDS=${STALL_SECONDS:-12}
WIDE_SECONDS=${WIDE_SECONDS:-12}
PACK_WIDE_SPP=${PACK_WIDE_SPP:-5}
PROD_SECONDS=${PROD_SECONDS:-12}
## Round 11 (T151-SYN-16B6T): the full 5,000-client cross-shard rung. Packed
## (PACK_SCALE_SPP logical shards per process) so 50 shards fit on a 4-core
## runner; unpacked 50 processes starves the coordinator (see the report).
SCALE_SECONDS=${SCALE_SECONDS:-15}
PACK_SCALE_SPP=${PACK_SCALE_SPP:-5}
RUN_WIDE=${RUN_WIDE:-1}
RUN_STALL=${RUN_STALL:-1}
RUN_10X100=${RUN_10X100:-1}
RUN_PROD=${RUN_PROD:-1}
RUN_SCALE50=${RUN_SCALE50:-1}
## Round 12 (T151-SYN-16B6T): the cross-shard CORRECTNESS probe (per-pair
## ordered, lossless, duplicate-free delivery across shards, identical to the
## single-shard control, and order kept across a 500 ms stall). It passes and
## fits CI (~3 min); RUN_ORDER=0 skips it.
RUN_ORDER=${RUN_ORDER:-1}
## Round 12: 100 x 100 = 10,000 clients. MANUAL by default (RUN_SCALE100=0).
## On a 4-core runner it reaches 10,000 clients with every tick under 50 ms
## (SPP=20: coordinator max ~39 ms, shard max ~30 ms, 0 over, 1.44 GB) but the
## packed profile sustains only ~3,200 events/s, so it cannot also clear the
## 40%-of-nominal event-rate gate. It is a diagnostic that reports the ceiling,
## not a CI gate; set RUN_SCALE100=1 on a bigger host or to read the ceiling.
RUN_SCALE100=${RUN_SCALE100:-0}
SCALE100_SECONDS=${SCALE100_SECONDS:-15}
PACK_SCALE100_SPP=${PACK_SCALE100_SPP:-20}
MAX_RSS_DRIFT_MB=${MAX_RSS_DRIFT_MB:-64}
MAX_COORDINATOR_DRIFT_MB=${MAX_COORDINATOR_DRIFT_MB:-32}
MAX_SHARD_DRIFT_MB=${MAX_SHARD_DRIFT_MB:-64}
MAX_GUEST_DRIFT_MB=${MAX_GUEST_DRIFT_MB:-32}
LOGROOT=$(mktemp -d "${TMPDIR:-/tmp}/mesh-soak-ci.XXXXXX")
# Round 10 (T151-SYN-16B6T): deterministic proof that the 50 ms shard tick
# budget carries pending work and leaves the same final world state after a
# 500 ms external stall as with no stall. Runs before the live mesh rungs.
echo "[ci-soak] === tick budget world-state probe ==="
sh "$ROOT_DIR/scripts/mesh_tick_budget_test.sh"
rc=0
trap 'rc=$?; if [ "$rc" -ne 0 ]; then echo "[ci-soak] FAILED: logs kept at $LOGROOT"; else rm -rf "$LOGROOT"; fi' EXIT

run_rung() {
	_name=$1
	_shards=$2
	_cps=$3
	_eps=$4
	_seconds=$5
	_churn=$6
	_spp=${7:-1}
	_rundir="$LOGROOT/$_name"
	mkdir -p "$_rundir"
	echo "[ci-soak] === $_name: shards=$_shards shards_per_process=$_spp clients_per_shard=$_cps events_per_shard_per_sec=$_eps seconds=$_seconds churn=$_churn ==="
	_hlog="$_rundir/harness.log"
	if ! TMPDIR="$_rundir" KEEP_LOGS=1 SHARDS="$_shards" SHARDS_PER_PROCESS="$_spp" \
		CLIENTS_PER_SHARD="$_cps" EVENTS_PER_SEC="$_eps" SECONDS="$_seconds" CHURN="$_churn" \
		sh "$ROOT_DIR/scripts/mesh_scale_harness.sh" >"$_hlog" 2>&1; then
		cat "$_hlog" || true
		echo "[ci-soak] harness failed for $_name (logs in $_rundir)"
		exit 1
	fi
	cat "$_hlog"
	_slog="$_rundir/summary.log"
	_summary_rc=0
	python3 "$ROOT_DIR/scripts/mesh_soak_summary.py" --dir "$_rundir" \
		--max-rss-drift-mb "$MAX_RSS_DRIFT_MB" \
		--max-coordinator-drift-mb "$MAX_COORDINATOR_DRIFT_MB" \
		--max-shard-drift-mb "$MAX_SHARD_DRIFT_MB" \
		--max-guest-drift-mb "$MAX_GUEST_DRIFT_MB" \
		>"$_slog" 2>&1 || _summary_rc=$?
	cat "$_slog" || true
	if [ "$_summary_rc" -ne 0 ]; then
		echo "[ci-soak] summary failed for $_name (exit $_summary_rc; logs in $_rundir)"
		for _f in "$_rundir"/mesh_coordinator.*.log "$_rundir"/mesh_client.*.log; do
			if [ -f "$_f" ]; then
				echo "--- tail $(basename "$_f") ---"
				tail -n 15 "$_f" || true
			fi
		done
		exit 1
	fi
}

run_prod_rung() {
	_name=$1
	_rundir="$LOGROOT/$_name"
	mkdir -p "$_rundir"
	if [ ! -f "$ROOT_DIR/scripts/mesh_prod_shard_project.sh" ]; then
		echo "[ci-soak] missing production shard profile script: $ROOT_DIR/scripts/mesh_prod_shard_project.sh"
		exit 1
	fi
	echo "[ci-soak] === $_name: shards=6 clients_per_shard=100 events_per_shard_per_sec=100 seconds=$PROD_SECONDS churn=1 shard_project=staged_production_profile coord_project=srv/scale_shard ==="
	if ! sh "$ROOT_DIR/scripts/mesh_prod_shard_project.sh" "$_rundir/prod_project"; then
		echo "[ci-soak] production shard project staging failed for $_name (logs in $_rundir)"
		exit 1
	fi
	_hlog="$_rundir/harness.log"
	if ! TMPDIR="$_rundir" KEEP_LOGS=1 SHARDS=6 CLIENTS_PER_SHARD=100 \
		EVENTS_PER_SEC=100 SECONDS="$PROD_SECONDS" CHURN=1 \
		SHARD_PROJECT="$_rundir/prod_project" \
		SHARD_SCRIPT="$ROOT_DIR/game/tests/support/mesh_shard.gd" \
		COORD_PROJECT="$ROOT_DIR/srv/scale_shard" \
		COORD_SCRIPT="$ROOT_DIR/game/tests/support/mesh_coordinator.gd" \
		sh "$ROOT_DIR/scripts/mesh_scale_harness.sh" >"$_hlog" 2>&1; then
		cat "$_hlog" || true
		echo "[ci-soak] harness failed for $_name (logs in $_rundir)"
		exit 1
	fi
	cat "$_hlog"
	_slog="$_rundir/summary.log"
	_summary_rc=0
	python3 "$ROOT_DIR/scripts/mesh_soak_summary.py" --dir "$_rundir" \
		--max-rss-drift-mb "$MAX_RSS_DRIFT_MB" \
		--max-coordinator-drift-mb "$MAX_COORDINATOR_DRIFT_MB" \
		--max-shard-drift-mb "$MAX_SHARD_DRIFT_MB" \
		--max-guest-drift-mb "$MAX_GUEST_DRIFT_MB" \
		>"$_slog" 2>&1 || _summary_rc=$?
	cat "$_slog" || true
	if [ "$_summary_rc" -ne 0 ]; then
		echo "[ci-soak] summary failed for $_name (exit $_summary_rc; logs in $_rundir)"
		for _f in "$_rundir"/mesh_coordinator.*.log "$_rundir"/mesh_shard.*.log "$_rundir"/mesh_client.*.log; do
			if [ -f "$_f" ]; then
				echo "--- tail $(basename "$_f") ---"
				tail -n 15 "$_f" || true
			fi
		done
		exit 1
	fi
}

run_rung "soak_6x100" 6 100 100 "$SOAK_SECONDS" 1
if [ "$RUN_STALL" = "1" ]; then
	_rundir="$LOGROOT/stall_6x100"
	mkdir -p "$_rundir"
	echo "[ci-soak] === stall_6x100: shards=6 clients_per_shard=100 events_per_shard_per_sec=100 seconds=$STALL_SECONDS churn=1 stall_ms=250 stall_at_s=5 shard_index=2 ==="
	_hlog="$_rundir/harness.log"
	if ! TMPDIR="$_rundir" KEEP_LOGS=1 SHARDS=6 CLIENTS_PER_SHARD=100 \
		EVENTS_PER_SEC=100 SECONDS="$STALL_SECONDS" CHURN=1 \
		STALL_MS=250 STALL_AT_S=5 STALL_SHARD_INDEX=2 \
		sh "$ROOT_DIR/scripts/mesh_scale_harness.sh" >"$_hlog" 2>&1; then
		cat "$_hlog" || true
		echo "[ci-soak] stall harness failed (logs in $_rundir)"
		exit 1
	fi
	cat "$_hlog"
fi
run_hard_stall() {
	_name=$1
	_shards=$2
	_cps=$3
	_eps=$4
	_spp=$5
	_indexes=$6
	_rundir="$LOGROOT/$_name"
	mkdir -p "$_rundir"
	echo "[ci-soak] === $_name: shards=$_shards shards_per_process=$_spp clients_per_shard=$_cps events_per_shard_per_sec=$_eps seconds=18 churn=1 stall_ms=500 stall_at_s=5 stall_interval_s=4 stall_repeat=3 shard_indexes=$_indexes ==="
	_hlog="$_rundir/harness.log"
	if ! TMPDIR="$_rundir" KEEP_LOGS=1 SHARDS="$_shards" SHARDS_PER_PROCESS="$_spp" \
		CLIENTS_PER_SHARD="$_cps" EVENTS_PER_SEC="$_eps" SECONDS=18 CHURN=1 \
		STALL_MS=500 STALL_AT_S=5 STALL_INTERVAL_S=4 STALL_REPEAT=3 \
		STALL_SHARD_INDEXES="$_indexes" STALL_GAP_US=350000 \
		sh "$ROOT_DIR/scripts/mesh_scale_harness.sh" >"$_hlog" 2>&1; then
		cat "$_hlog" || true
		echo "[ci-soak] hard stall harness failed (logs in $_rundir)"
		exit 1
	fi
	cat "$_hlog"
}

if [ "$RUN_WIDE" = "1" ]; then
	run_rung "wide_10x60" 10 60 60 "$WIDE_SECONDS" 1 "$PACK_WIDE_SPP"
	run_rung "wide_20x30" 20 30 30 "$WIDE_SECONDS" 1 "$PACK_WIDE_SPP"
fi
if [ "$RUN_STALL" = "1" ]; then
	run_hard_stall "hard_stall_10x100" 10 100 100 1 "2,3"
	if [ "$RUN_WIDE" = "1" ]; then
		run_hard_stall "hard_stall_20x30" 20 30 30 "$PACK_WIDE_SPP" "2,7"
	fi
fi
if [ "$RUN_10X100" = "1" ]; then
	run_rung "wide_10x100" 10 100 100 "$WIDE_SECONDS" 1
fi
if [ "$RUN_PROD" = "1" ]; then
	run_prod_rung "prod_6x100"
fi
# Round 11 (T151-SYN-16B6T): cross-shard routing at the full 5,000-client
# target. 25 x 100 is the intermediate step, 50 x 100 = 5,000 clients is the
# full target. Packed so 50 logical shards fit a 4-core runner; each logical
# shard keeps the 50 ms tick budget including routed sends and the summary
# gates the same fields (0 dropped, 0 join failures, shard p99 < 50 ms,
# 0 pending at exit, coordinator 0-over, RSS drift).
if [ "$RUN_SCALE50" = "1" ]; then
	run_rung "scale_25x100" 25 100 100 "$SCALE_SECONDS" 1 "$PACK_SCALE_SPP"
	run_rung "scale_50x100" 50 100 100 "$SCALE_SECONDS" 1 "$PACK_SCALE_SPP"
fi
# Round 12 (T151-SYN-16B6T): the cross-shard CORRECTNESS probe. Round 11 proved
# 5,000 clients route without loss (counts); this proves the property those
# counts only imply -- per-pair ordered, lossless, duplicate-free delivery
# across shards, identical to the single-shard control, and order kept across a
# 500 ms stall. It runs 3 small deterministic rungs (~3 min) and fits CI.
if [ "$RUN_ORDER" = "1" ]; then
	echo "[ci-soak] === cross-shard ordering probe (2-shard + single-shard control + 500 ms stall) ==="
	if ! sh "$ROOT_DIR/scripts/mesh_order_probe.sh"; then
		echo "[ci-soak] cross-shard ordering probe FAILED"
		exit 1
	fi
fi
# Round 12: 100 x 100 = 10,000 clients, MANUAL (RUN_SCALE100=0). On a 4-core
# runner this reaches 10,000 clients with every tick under 50 ms but only
# ~3,200 events/s, so the rate gate reports the ceiling rather than passing.
if [ "$RUN_SCALE100" = "1" ]; then
	echo "[ci-soak] === scale_100x100 MANUAL diagnostic: 10,000 clients (reports the 4-core ceiling; the event-rate gate is expected to flag it) ==="
	run_rung "scale_100x100" 100 100 100 "$SCALE100_SECONDS" 1 "$PACK_SCALE100_SPP"
fi

echo "[ci-soak] all requested mesh rungs PASS"
