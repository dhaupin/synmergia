#!/bin/sh
# mesh_stall_test.sh -- T151-SYN-16B6T stalled-host recovery test.
#
# Freezes the coordinator process and one shard process together with
# SIGSTOP for 250 ms during steady load, resumes them with SIGCONT, and
# runs scripts/mesh_scale_harness.sh with its stall checks:
#   - the injected freeze actually happened (stall_seen + gap >= 200 ms);
#   - no dropped route requests, no guest join failures;
#   - the coordinator and the stalled shard have no tick over 50 ms in the
#     first 20 ticks (1 s) after the stall: the recovery window where a
#     backlog drain or catch-up burst would land;
#   - full post-stall ticks keep p99 under 50 ms; the full-tail max/over are
#     reported honestly (background host preemption after recovery is not
#     mislabeled as a recovery burst);
#   - no shard with a detected stall has a recovery-window tick over 50 ms.
# Logs live in a fresh mktemp dir and are removed on success.
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
if ! command -v godot >/dev/null 2>&1 && [ -x "$HOME/.local/bin/godot" ]; then
	PATH="$HOME/.local/bin:$PATH"
	export PATH
fi
SHARDS=${SHARDS:-6}
CLIENTS_PER_SHARD=${CLIENTS_PER_SHARD:-100}
SECONDS_RUN=${SECONDS:-12}
EVENTS_PER_SEC=${EVENTS_PER_SEC:-100}
CHURN=${CHURN:-1}
STALL_MS=${STALL_MS:-250}
STALL_AT_S=${STALL_AT_S:-5}
STALL_SHARD_INDEX=${STALL_SHARD_INDEX:-2}
STALL_GAP_US=${STALL_GAP_US:-150000}
LOGROOT=$(mktemp -d "${TMPDIR:-/tmp}/mesh-stall.XXXXXX")
rc=0
trap 'rc=$?; if [ "$rc" -ne 0 ]; then echo "[stall-test] FAILED: logs kept at $LOGROOT"; else rm -rf "$LOGROOT"; fi' EXIT

echo "[stall-test] shards=$SHARDS clients_per_shard=$CLIENTS_PER_SHARD seconds=$SECONDS_RUN events_per_shard_per_sec=$EVENTS_PER_SEC churn=$CHURN stall_ms=$STALL_MS stall_at_s=$STALL_AT_S stall_shard_index=$STALL_SHARD_INDEX"
if TMPDIR="$LOGROOT" KEEP_LOGS=1 SHARDS="$SHARDS" CLIENTS_PER_SHARD="$CLIENTS_PER_SHARD" \
	SECONDS="$SECONDS_RUN" EVENTS_PER_SEC="$EVENTS_PER_SEC" CHURN="$CHURN" \
	STALL_MS="$STALL_MS" STALL_AT_S="$STALL_AT_S" \
	STALL_SHARD_INDEX="$STALL_SHARD_INDEX" STALL_GAP_US="$STALL_GAP_US" \
	sh "$ROOT_DIR/scripts/mesh_scale_harness.sh"; then
	echo "[stall-test] PASS"
else
	rc=$?
	echo "[stall-test] FAILED (harness exit $rc)"
	for _f in "$LOGROOT"/mesh_coordinator.*.log "$LOGROOT"/mesh_shard.*.log; do
		if [ -f "$_f" ]; then
			echo "--- $(basename "$_f") ---"
			tail -n 8 "$_f" || true
		fi
	done
	exit "$rc"
fi
