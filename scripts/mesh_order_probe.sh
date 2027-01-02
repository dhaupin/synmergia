#!/bin/sh
# mesh_order_probe.sh -- cross-shard ordering / correctness probe
# (T151-SYN-16B6T round 12).
#
# Round 11 proved 5,000 clients route without loss (counts). This probe proves
# the property those counts only imply: two clients on DIFFERENT shards see the
# SAME ordered event stream, with nothing duplicated, reordered or lost, and the
# stream is identical to the single-shard control. It drives the real mesh
# (broker + coordinator + real ENet shards + the real TcpShardBus routing) with
# ORDER_PROBE=1, so each shard emits a fixed rate of sequenced route requests
# (alternating a "move" and a "chat" per tick) and records, per SOURCE shard,
# whether the seqs arrived in strictly increasing order with no dups/gaps.
#
# Three cases, each a small deterministic run (a few clients, one event/tick):
#   1. order_2shard   -- 2 shards x 1 client: each shard receives the other's
#                        stream in order 0..N-1, delivery count == emit count.
#   2. order_control  -- 1 shard x 2 clients (self-routed): the same canonical
#                        ordered stream, proving cross-shard == single-shard
#                        state (the control for case 1).
#   3. order_stall    -- 2 shards x 1 client with a 500 ms freeze of the
#                        coordinator + shard_2 mid-run: after recovery the
#                        per-pair order still holds (0 dups, 0 gaps).
#
# scripts/mesh_order_verify.py reads the ORDER-EMIT/ORDER-PROBE lines and gates
# every leg; a lost, duplicated or reordered event fails the run. Logs live in a
# fresh mktemp dir and are removed on success; on failure the path is printed.
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
if ! command -v godot >/dev/null 2>&1 && [ -x "$HOME/.local/bin/godot" ]; then
	PATH="$HOME/.local/bin:$PATH"
	export PATH
fi
SECONDS_RUN=${ORDER_SECONDS:-8}
STALL_SECONDS=${ORDER_STALL_SECONDS:-10}
LOGROOT=$(mktemp -d "${TMPDIR:-/tmp}/mesh-order-probe.XXXXXX")
rc=0
trap 'rc=$?; if [ "$rc" -ne 0 ]; then echo "[order-probe] FAILED: logs kept at $LOGROOT"; else rm -rf "$LOGROOT"; fi' EXIT

run_case() {
	_name=$1
	_shards=$2
	_cps=$3
	_eps=$4
	_seconds=$5
	_stall_ms=$6
	_stall_idx=$7
	_churn=${8:-1}
	_rundir="$LOGROOT/$_name"
	mkdir -p "$_rundir"
	echo "[order-probe] === $_name: shards=$_shards clients_per_shard=$_cps events_per_shard_per_sec=$_eps seconds=$_seconds stall_ms=$_stall_ms stall_shard_index=$_stall_idx ==="
	_hlog="$_rundir/harness.log"
	if ! ORDER_PROBE=1 TMPDIR="$_rundir" KEEP_LOGS=1 SHARDS="$_shards" SHARDS_PER_PROCESS=1 \
		CLIENTS_PER_SHARD="$_cps" EVENTS_PER_SEC="$_eps" SECONDS="$_seconds" CHURN="$_churn" \
		STALL_MS="$_stall_ms" STALL_AT_S=3 STALL_SHARD_INDEX="$_stall_idx" \
		HANDOFF_EVERY_MS="${HANDOFF_EVERY_MS:-0}" \
		sh "$ROOT_DIR/scripts/mesh_scale_harness.sh" >"$_hlog" 2>&1; then
		cat "$_hlog" || true
		echo "[order-probe] mesh harness failed for $_name (logs in $_rundir)"
		exit 1
	fi
	grep -E "MESH SCALE HARNESS: (PASS|FAIL)" "$_hlog" || true
}

verify_case() {
	_name=$1
	_label=$2
	_extra=${3:-}
	if ! python3 "$ROOT_DIR/scripts/mesh_order_verify.py" --dir "$LOGROOT/$_name" \
		--label "$_label" --expect-sources 1 --min-events 20 $_extra; then
		echo "[order-probe] ORDER VERIFY FAILED for $_name"
		for _f in "$LOGROOT/$_name"/mesh_shard.*.log; do
			[ -f "$_f" ] && { echo "--- ORDER lines $(basename "$_f") ---"; grep -E "ORDER-(EMIT|PROBE)" "$_f" || true; }
		done
		exit 1
	fi
}

run_case order_2shard 2 1 20 "$SECONDS_RUN" 0 2
verify_case order_2shard "2shard"

run_case order_control 1 2 20 "$SECONDS_RUN" 0 1
verify_case order_control "control_1shard"

run_case order_stall 2 1 20 "$STALL_SECONDS" 500 2
verify_case order_stall "2shard_stall_500ms"

# Case 4 (T0G2MM-SYN-TVBTF): a handoff every second while the stream runs.
# The ordering law is unchanged; what changes is that the OWNER of a client
# moves mid-stream, so a stream that reset, restarted its seq or lost an
# event at the seam fails here. --require-handoff refuses the case unless
# real handoffs landed, so it cannot pass vacuously.
#
# CHURN=0 on purpose: a shard reports its LIVE PEER count, so with churn
# on, a handoff (roster ownership) and a join/leave (sockets) fight over
# the same per-shard counter and the roster-sum invariant is not a law --
# it read mismatch_ticks=57 in the first cut of this case. Ownership moves
# before sockets do; that seam is the row after this one.
HANDOFF_EVERY_MS=1000
export HANDOFF_EVERY_MS
run_case order_handoff 2 2 20 "$SECONDS_RUN" 0 2 0
verify_case order_handoff "2shard_handoff_1s" "--require-handoff"
HANDOFF_EVERY_MS=0
export HANDOFF_EVERY_MS

echo "[order-probe] cross-shard ordering probe PASS (2-shard, single-shard control, 500 ms stall recovery, handoff every 1 s)"
