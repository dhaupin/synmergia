#!/bin/sh
# mesh_hard_stall_test.sh -- T151-SYN-16B6T round 9 hard-stall recovery test.
#
# Freezes the coordinator process and two shard processes together with
# SIGSTOP for 500 ms, three times in a row (starts at 5 s, then every 4 s),
# during steady churn load, resumes them with SIGCONT, and runs
# scripts/mesh_scale_harness.sh with its multi-stall checks:
#   - all three injected freezes observed by the coordinator and both target
#     shards (stall_count == 3, gap >= max(STALL_GAP_US, 350 ms));
#   - no dropped route requests, no guest join failures;
#   - every 20-tick recovery window after each freeze has p99/max <= 50 ms
#     and 0 ticks over for the coordinator and every shard that saw a stall;
#   - post-stall tail p99 stays <= 50 ms; full-tail max/over are reported.
# Default rung is 10 x 100, 18 s, CHURN=1, 1,000 events/s. Override SHARDS,
# CLIENTS_PER_SHARD, SECONDS, EVENTS_PER_SEC, CHURN, STALL_* to run 20 x 30.
# Logs live in a fresh mktemp dir and are removed on success.
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
if ! command -v godot >/dev/null 2>&1 && [ -x "$HOME/.local/bin/godot" ]; then
	PATH="$HOME/.local/bin:$PATH"
	export PATH
fi
SHARDS=${SHARDS:-10}
SHARDS_PER_PROCESS=${SHARDS_PER_PROCESS:-1}
CLIENTS_PER_SHARD=${CLIENTS_PER_SHARD:-100}
SECONDS_RUN=${SECONDS:-18}
EVENTS_PER_SEC=${EVENTS_PER_SEC:-100}
CHURN=${CHURN:-1}
STALL_MS=${STALL_MS:-500}
STALL_AT_S=${STALL_AT_S:-5}
STALL_INTERVAL_S=${STALL_INTERVAL_S:-4}
STALL_REPEAT=${STALL_REPEAT:-3}
STALL_SHARD_INDEXES=${STALL_SHARD_INDEXES:-2,3}
STALL_GAP_US=${STALL_GAP_US:-350000}
LOGROOT=$(mktemp -d "${TMPDIR:-/tmp}/mesh-hard-stall.XXXXXX")
rc=0
trap 'rc=$?; if [ "$rc" -ne 0 ]; then echo "[hard-stall] FAILED: logs kept at $LOGROOT"; else rm -rf "$LOGROOT"; fi' EXIT

echo "[hard-stall] shards=$SHARDS shards_per_process=$SHARDS_PER_PROCESS clients_per_shard=$CLIENTS_PER_SHARD seconds=$SECONDS_RUN events_per_shard_per_sec=$EVENTS_PER_SEC churn=$CHURN stall_ms=$STALL_MS stall_at_s=$STALL_AT_S stall_interval_s=$STALL_INTERVAL_S stall_repeat=$STALL_REPEAT stall_shard_indexes=$STALL_SHARD_INDEXES stall_gap_us=$STALL_GAP_US"
if TMPDIR="$LOGROOT" KEEP_LOGS=1 SHARDS="$SHARDS" SHARDS_PER_PROCESS="$SHARDS_PER_PROCESS" \
	CLIENTS_PER_SHARD="$CLIENTS_PER_SHARD" \
	SECONDS="$SECONDS_RUN" EVENTS_PER_SEC="$EVENTS_PER_SEC" CHURN="$CHURN" \
	STALL_MS="$STALL_MS" STALL_AT_S="$STALL_AT_S" \
	STALL_INTERVAL_S="$STALL_INTERVAL_S" STALL_REPEAT="$STALL_REPEAT" \
	STALL_SHARD_INDEXES="$STALL_SHARD_INDEXES" STALL_GAP_US="$STALL_GAP_US" \
	sh "$ROOT_DIR/scripts/mesh_scale_harness.sh"; then
	echo "[hard-stall] PASS"
else
	rc=$?
	echo "[hard-stall] FAILED (harness exit $rc)"
	for _f in "$LOGROOT"/mesh_coordinator.*.log "$LOGROOT"/mesh_shard.*.log; do
		if [ -f "$_f" ]; then
			echo "--- $(basename "$_f") ---"
			tail -n 8 "$_f" || true
		fi
	done
	exit "$rc"
fi
