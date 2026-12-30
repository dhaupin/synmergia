#!/bin/sh
# nm_scale_harness.sh -- the NetworkManager/ENet 100-slot scale harness.
#
# Loads the REAL NetworkManager ENet server (start_server, MAX_PLAYERS slots
# read from the source) with real ENet clients from a handful of guest OS
# processes (PEERS_PER_PROC peers each, so 100 clients run from 4-5 processes).
# Each tick (20 Hz) the host sends the state snapshot through the real
# NetworkManager door and records tick cost p50/p99/max, the bytes queued per
# tick, joins/leaves, RSS and CPU. Round 4 (T142-SYN-2MWMJ): AOI_RADIUS=0
# (default) keeps the full broadcast baseline (broadcast_world_state, one
# snapshot x every peer); AOI_RADIUS=25 sends each peer only rows within 25 m
# of its seat (plus global rows) through broadcast_world_state_scoped, and
# DELTA=1 (default) sends only rows changed since that peer's previous tick.
# Guests measure join latency, packets/bytes received, guest CPU ms and, with
# CHURN=1 (default), repeatedly leave and rejoin while the session runs.
#
# With OVERCAP=1 (default when CLIENTS==cap) one extra peer is booted with the
# guests but waits on a ready file; the runner touches it when the host reports
# HOST FULL. NetworkManager must refuse it BY NAME ("server full (N players)")
# in its log and disconnect it, and the guest must see the refusal.
#
# The host also prints a memory curve: one `HOST MEM t=.. rss_kb=.. hwm_kb=..
# live=.. joins=.. leaves=.. ticks=..` line every MEM_EVERY_MS (default 5000),
# plus a SETTLE_MS window after the hold (for a long soak: keep the host up
# with no peers left and show whether RSS comes back).
#
# Usage:
#   sh scripts/nm_scale_harness.sh                       # cap (100) clients, 20 s
#   CLIENTS=32 SECONDS=20 sh scripts/nm_scale_harness.sh
#   CHURN=0 sh scripts/nm_scale_harness.sh
#   PEERS_PER_PROC=20 sh scripts/nm_scale_harness.sh
#   PEERS_PER_PROC=16 MEM_EVERY_MS=5000 SETTLE_MS=20000 \
#     CLIENTS=64 SECONDS=660 sh scripts/nm_scale_harness.sh   # 11 min soak
#   AOI_RADIUS=25 sh scripts/nm_scale_harness.sh            # per-peer AOI + delta
#   AOI_RADIUS=25 DELTA=0 sh scripts/nm_scale_harness.sh    # AOI rows, no delta
#   KEEP_LOGS=1 sh scripts/nm_scale_harness.sh
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
GAME_DIR="$ROOT_DIR/game"
GODOT_BIN=${GODOT_BIN:-godot}
SECONDS_RUN=${SECONDS:-20}
CHURN=${CHURN:-1}
STAMP=$$
LOG_DIR=${TMPDIR:-/tmp}
HOST_LOG="$LOG_DIR/nm_scale_host.$STAMP.log"
PEERS_PER_PROC=${PEERS_PER_PROC:-25}
## Ms between a guest process's first connection attempts (default 0 = burst).
STAGGER_MS=${STAGGER_MS:-0}
## Host memory curve: one HOST MEM line every MEM_EVERY_MS (default 5000), and
## after the clients finish, a SETTLE_MS window (default 0) keeps the host up
## while it samples memory with no peers left (did RSS come back?).
MEM_EVERY_MS=${MEM_EVERY_MS:-5000}
SETTLE_MS=${SETTLE_MS:-0}
OVERCAP=${OVERCAP:-}
## Round 4 scoping: AOI_RADIUS=0 is the legacy full broadcast; > 0 scopes each
## peer to rows near it (metres); DELTA=1 sends only changed rows per peer.
AOI_RADIUS=${AOI_RADIUS:-0}
DELTA=${DELTA:-1}

CAP=$(python3 - "$ROOT_DIR/game/core/autoload/network_manager.gd" <<'PY'
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
m = re.search(r"^var MAX_PLAYERS:\s*int\s*=\s*(\d+)", text, re.M)
if not m:
    raise SystemExit("nm_scale_harness: cannot read NetworkManager.MAX_PLAYERS from %s" % sys.argv[1])
print(m.group(1))
PY
) || { echo "REFUSED: cannot read the transport cap from network_manager.gd"; exit 1; }
CLIENTS=${CLIENTS:-$CAP}
if [ -z "$OVERCAP" ]; then
	if [ "$CLIENTS" -eq "$CAP" ]; then OVERCAP=1; else OVERCAP=0; fi
fi
HOST_PID=""
CLIENT_PIDS=""

cleanup() {
	# Kill by explicit PID, never by pattern: another chat may share this box.
	for pid in $CLIENT_PIDS "$HOST_PID"; do
		if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
			kill "$pid" 2>/dev/null || true
		fi
	done
	if [ "${KEEP_LOGS:-0}" != "1" ]; then
		rm -f "$HOST_LOG" "$LOG_DIR"/nm_scale_client."$STAMP".*.log "$LOG_DIR/nm_scale_overcap.ready.$STAMP"
	fi
}
trap cleanup EXIT

refuse() {
	echo "REFUSED: $1"
	if [ -f "$HOST_LOG" ]; then
		echo "--- host log ($HOST_LOG) ---"
		tail -n 20 "$HOST_LOG"
	fi
	exit 1
}

case "$CLIENTS" in
	''|*[!0-9]*) refuse "CLIENTS must be a positive integer (got '$CLIENTS')" ;;
esac
if [ "$CLIENTS" -lt 1 ] || [ "$CLIENTS" -gt "$CAP" ]; then
	refuse "CLIENTS=$CLIENTS is outside 1..$CAP (NetworkManager.MAX_PLAYERS)"
fi
if [ "$OVERCAP" = "1" ] && [ "$CLIENTS" -ne "$CAP" ]; then
	refuse "OVERCAP=1 needs the server loaded to its cap (CLIENTS=$CLIENTS, cap=$CAP)"
fi

free_port() {
	python3 - <<'PY'
import socket
for port in range(18320, 18461):
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        sock.bind(("127.0.0.1", port))
    except OSError:
        sock.close()
        continue
    sock.close()
    print(port)
    break
else:
    raise SystemExit(1)
PY
}

wait_line() {
	# wait_line <file> <pid> <regex> <tries-x-0.1s>
	file=$1; pid=$2; pattern=$3; tries=$4; i=0
	while [ "$i" -lt "$tries" ]; do
		if grep -q "$pattern" "$file" 2>/dev/null; then
			return 0
		fi
		if ! kill -0 "$pid" 2>/dev/null; then
			return 1
		fi
		i=$((i + 1))
		sleep 0.1
	done
	return 1
}

if [ ! -d "$GAME_DIR/.godot" ]; then
	refuse "no import cache at $GAME_DIR/.godot; run the test runner or --import once to warm it"
fi

if [ -z "${PORT:-}" ]; then
	PORT=$(free_port) || refuse "no free UDP port in 18320-18460"
fi
HOLD=$((SECONDS_RUN + 90))
echo "[nmscale] port=$PORT cap=$CAP clients=$CLIENTS seconds=$SECONDS_RUN churn=$CHURN overcap=$OVERCAP peers_per_proc=$PEERS_PER_PROC aoi_radius=$AOI_RADIUS delta=$DELTA"

"$GODOT_BIN" --headless --path "$GAME_DIR" --script res://tests/support/nm_scale_host.gd \
	-- --port="$PORT" --clients="$CLIENTS" --hold="$HOLD" \
	--mem_every_ms="$MEM_EVERY_MS" --settle_ms="$SETTLE_MS" \
	--aoi_radius="$AOI_RADIUS" --delta="$DELTA" \
	>"$HOST_LOG" 2>&1 &
HOST_PID=$!
wait_line "$HOST_LOG" "$HOST_PID" '^HOST READY ' 400 || refuse "the host never printed HOST READY within 40 s"

# Split the clients over guest OS processes of PEERS_PER_PROC ENet peers each.
INDEX=0
REMAINING=$CLIENTS
while [ "$REMAINING" -gt 0 ]; do
	THIS=$PEERS_PER_PROC
	if [ "$THIS" -gt "$REMAINING" ]; then THIS=$REMAINING; fi
	LOG="$LOG_DIR/nm_scale_client.$STAMP.$INDEX.log"
	"$GODOT_BIN" --headless --path "$GAME_DIR" --script res://tests/support/nm_scale_client.gd \
		-- --port="$PORT" --index="$INDEX" --peers="$THIS" --seconds="$SECONDS_RUN" --churn="$CHURN" --stagger_ms="$STAGGER_MS" \
		>"$LOG" 2>&1 &
	CLIENT_PIDS="$CLIENT_PIDS $!"
	REMAINING=$((REMAINING - THIS))
	INDEX=$((INDEX + 1))
done

OVERCAP_READY=""
if [ "$OVERCAP" = "1" ]; then
	# The over-cap peer boots now but waits on a ready file; the runner touches
	# it the moment the host reports HOST FULL, so the control meets the server
	# while it is really at its cap (before the first churn seat frees).
	OVERCAP_READY="$LOG_DIR/nm_scale_overcap.ready.$STAMP"
	rm -f "$OVERCAP_READY"
	LOG="$LOG_DIR/nm_scale_client.$STAMP.overcap.log"
	"$GODOT_BIN" --headless --path "$GAME_DIR" --script res://tests/support/nm_scale_client.gd \
		-- --port="$PORT" --index="overcap" --peers=1 --seconds=6 --churn=0 --overcap=1 --wait_file="$OVERCAP_READY" \
		>"$LOG" 2>&1 &
	CLIENT_PIDS="$CLIENT_PIDS $!"
	wait_line "$HOST_LOG" "$HOST_PID" '^HOST FULL ' 400 || refuse "the host never reached its cap (no HOST FULL line)"
	: > "$OVERCAP_READY"
fi

for pid in $CLIENT_PIDS; do
	code=0
	wait "$pid" || code=$?
	if [ "$code" -ne 0 ]; then
		refuse "a client process exited $code"
	fi
done
CLIENT_PIDS=""

HOST_CODE=0
wait "$HOST_PID" || HOST_CODE=$?
HOST_PID=""
if [ "$HOST_CODE" -ne 0 ]; then
	refuse "the host exited $HOST_CODE"
fi

python3 - "$HOST_LOG" "$LOG_DIR/nm_scale_client.$STAMP" "$CAP" "$CLIENTS" "$SECONDS_RUN" "$OVERCAP" <<'PY'
import glob
import re
import sys

host_log, client_prefix, cap, clients, seconds = (
    sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), float(sys.argv[5]))
overcap = sys.argv[6] == "1"
FAIL = []


def read(path):
    with open(path, "r", encoding="utf-8", errors="replace") as handle:
        return handle.read()


def kv(line):
    row = {}
    for m in re.finditer(r'(\w+)=("([^"]*)"|\S+)', line):
        row[m.group(1)] = m.group(3) if m.group(3) is not None else m.group(2)
    return row


def first_line(text, tag):
    for line in text.splitlines():
        if line.startswith(tag):
            return line
    return None


def num(row, key, default=-1.0):
    try:
        return float(row[key])
    except (KeyError, ValueError):
        return default


def check(ok, label, detail=""):
    print(("PASS: " if ok else "FAIL: ") + label + (" " + detail if detail else ""))
    if not ok:
        FAIL.append(label)


host_text = read(host_log)
host_line = first_line(host_text, "HOST RESULT ")
if host_line is None:
    print("REFUSED: the host log holds no HOST RESULT line")
    print(host_text[-2000:])
    sys.exit(1)
host = kv(host_line)

client_rows = []
overcap_rows = []
for path in sorted(glob.glob(client_prefix + ".*.log")):
    text = read(path)
    line = first_line(text, "CLIENT RESULT ")
    if line is None:
        print("REFUSED: client log %s holds no CLIENT RESULT line" % path)
        print(text[-1500:])
        sys.exit(1)
    row = kv(line)
    if row.get("index") == "overcap":
        overcap_rows.append(row)
    else:
        client_rows.append(row)

client_rows.sort(key=lambda r: int(num(r, "index", 0)))
joins = sum(int(num(r, "joins", 0)) for r in client_rows)
leaves = sum(int(num(r, "leaves", 0)) for r in client_rows)
failures = sum(int(num(r, "failures", 0)) for r in client_rows)
joins_done = [r for r in client_rows if int(num(r, "joins", 0)) >= 1]

check(len(client_rows) >= 1, "guest processes reported a result", "(%d)" % len(client_rows))
check(int(num(host, "peak_peers", 0)) == clients,
      "the host's peak live peers equals the %d loaded clients" % clients,
      "(peak %s, joins %s)" % (host.get("peak_peers"), host.get("joins")))
check(int(num(host, "joins", 0)) >= clients,
      "the host saw at least %d distinct joins" % clients,
      "(joins %s, leaves %s, churn joins %s)" % (host.get("joins"), host.get("leaves"), joins))
check(all(int(num(r, "joins", 0)) >= 1 for r in client_rows),
      "every guest process completed at least one join",
      "(connect failures %d)" % failures)
check(all(r.get("join_p50_ms") not in (None, "-1") for r in joins_done),
      "every guest process completed joins with a measured latency")
check(all(r.get("cpu_ms") not in (None, "-1") for r in client_rows),
      "every guest process reported guest CPU (cpu_ms)",
      "(%s)" % ",".join(str(r.get("cpu_ms")) for r in client_rows))
check(num(host, "bytes_per_tick_peak", 0) > 0 and num(host, "bytes_sent", 0) > 0,
      "the host queued a positive number of bytes",
      "(bytes_per_tick_peak=%s bytes_sent=%s)" % (
          host.get("bytes_per_tick_peak"), host.get("bytes_sent")))
if host.get("mode") in ("aoi", "aoi_delta"):
    check(num(host, "bytes_per_tick_peak", 0) < num(host, "full_broadcast_bytes_per_tick", 0),
          "AOI/delta scoping sends fewer bytes per tick than full broadcast",
          "(peak %s vs full %s)" % (
              host.get("bytes_per_tick_peak"), host.get("full_broadcast_bytes_per_tick")))

if overcap:
    check(len(overcap_rows) == 1, "the over-cap peer reported a result",
          "(got %d)" % len(overcap_rows))
    if overcap_rows:
        row = overcap_rows[0]
        check(row.get("overcap_refused") == "1",
              "the over-cap peer was refused by the server at the cap, never kept",
              "(connected=%s refused=%s admitted_in_churn_gap=%s attempts=%s)" % (
                  row.get("overcap_connected"), row.get("overcap_refused"),
                  row.get("overcap_admitted_attempts"), row.get("joins")))
    full_line = "server full (%d players)" % cap
    check(full_line in host_text,
          "the host log names the refusal it sent", "(%r)" % full_line)

# ---- the numbers, for the receipt ----------------------------------------
tick_p50 = num(host, "tick_p50_us") / 1000.0
tick_p99 = num(host, "tick_p99_us") / 1000.0
tick_max = num(host, "tick_max_us") / 1000.0
wall_s = max(0.001, num(host, "wall_ms") / 1000.0)
guest_bytes = sum(int(num(r, "bytes", 0)) for r in client_rows)
guest_packets = sum(int(num(r, "packets", 0)) for r in client_rows)
join_p50 = max([num(r, "join_p50_ms") for r in client_rows] or [-1])
join_p99 = max([num(r, "join_p99_ms") for r in client_rows] or [-1])
join_max = max([num(r, "join_max_ms") for r in client_rows] or [-1])
conn_p50 = max([num(r, "connect_p50_ms") for r in client_rows] or [-1])
conn_p99 = max([num(r, "connect_p99_ms") for r in client_rows] or [-1])
conn_max = max([num(r, "connect_max_ms") for r in client_rows] or [-1])
print("[nmscale] cap=%d clients=%d churn=%s overcap=%s seconds=%.0f" % (
    cap, clients, "on", overcap, seconds))
print("[nmscale] host: peak_peers=%s joins=%s leaves=%s ticks=%s (tick budget 50 ms)" % (
    host.get("peak_peers"), host.get("joins"), host.get("leaves"), host.get("ticks")))
print("[nmscale] host tick_ms: p50=%.2f p99=%.2f max=%.2f over_budget_ticks=%s/%s" % (
    tick_p50, tick_p99, tick_max, host.get("tick_over_budget"), host.get("ticks")))
print("[nmscale] snapshot: bytes_per_snapshot=%s bytes_per_tick_at_peak=%s bytes_per_tick_max=%s bytes_sent=%s guest_bytes_recv=%s guest_packets_recv=%s" % (
    host.get("snap_bytes_peak"), host.get("bytes_per_tick_peak"),
    host.get("bytes_per_tick_max"), host.get("bytes_sent"),
    guest_bytes, guest_packets))
print("[nmscale] scope: mode=%s aoi_radius=%s delta=%s bytes_per_tick_peak=%s bytes_per_tick_avg=%s full_broadcast_bytes_per_tick=%s" % (
    host.get("mode"), host.get("aoi_radius"), host.get("delta"),
    host.get("bytes_per_tick_peak"), host.get("bytes_per_tick_avg"),
    host.get("full_broadcast_bytes_per_tick")))
guest_cpu_total = sum(int(num(r, "cpu_ms", 0)) for r in client_rows)
print("[nmscale] guest cpu: total_ms=%d per_proc_ms=%s" % (
    guest_cpu_total, ",".join(str(r.get("cpu_ms")) for r in client_rows)))
print("[nmscale] host memory/cpu: rss_kb=%s rss_peak_kb=%s cpu_ms=%s wall_ms=%s" % (
    host.get("rss_kb"), host.get("rss_peak_kb"), host.get("cpu_ms"), host.get("wall_ms")))
print("[nmscale] host join/tick gaps: first_join_ms=%s last_join_ms=%s tick_gap_max_ms=%.2f" % (
    host.get("first_join_ms"), host.get("last_join_ms"), num(host, "tick_gap_max_us") / 1000.0))
mem_lines = [l for l in host_text.splitlines() if l.startswith("HOST MEM ")]
print("[nmscale] host mem curve: samples=%d" % len(mem_lines))
for line in mem_lines:
    row = kv(line)
    print("[nmscale] host mem t=%ss rss_mb=%.1f hwm_mb=%.1f live=%s joins=%s leaves=%s ticks=%s" % (
        row.get("t"), num(row, "rss_kb") / 1024.0, num(row, "hwm_kb") / 1024.0,
        row.get("live"), row.get("joins"), row.get("leaves"), row.get("ticks")))
print("[nmscale] guest churn: joins=%d leaves=%d connect_failures=%d join_p50_ms=%d join_p99_ms=%d join_max_ms=%d enet_connect_p50_ms=%d enet_connect_p99_ms=%d enet_connect_max_ms=%d" % (
    joins, leaves, failures, join_p50, join_p99, join_max, conn_p50, conn_p99, conn_max))
for row in client_rows:
    print("[nmscale] guest[%s] peers=%s joins=%s leaves=%s failures=%s join_p50=%s join_p99=%s join_max=%s enet_connect_p50=%s enet_connect_p99=%s enet_connect_max=%s packets=%s bytes=%s rss_kb=%s cpu_ms=%s" % (
        row.get("index"), row.get("peers"), row.get("joins"), row.get("leaves"),
        row.get("failures"), row.get("join_p50_ms"), row.get("join_p99_ms"),
        row.get("join_max_ms"), row.get("connect_p50_ms"), row.get("connect_p99_ms"),
        row.get("connect_max_ms"), row.get("packets"), row.get("bytes"), row.get("rss_kb"),
        row.get("cpu_ms")))

if FAIL:
    print("REFUSED: %d check(s) failed: %s" % (len(FAIL), ", ".join(FAIL)))
    sys.exit(1)
print("NM SCALE HARNESS: PASS")
PY
