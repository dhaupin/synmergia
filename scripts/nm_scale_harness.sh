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
# HOST FULL. Round 4 item 2 (T143-SYN-JJCNW): NetworkManager now puts a peer
# past the cap in a bounded join queue. At a stationary full session (CHURN=0)
# the over-cap guest stays connected with no state until the queue timeout,
# then the server sends its named refusal ("server full (N players)") and
# disconnects after 0.2 s; the runner checks the wait time and the refusal.
# Under churn (CHURN=1) a freed seat promotes the waiting guest; the runner
# checks host queue_promoted >= 1 and overcap_admitted_attempts >= 1, and the
# peak live peers check proves it never raised live above the cap.
#
# The host also prints a memory curve: one `HOST MEM t=.. rss_kb=.. hwm_kb=..
# live=.. joins=.. leaves=.. ticks=..` line every MEM_EVERY_MS (default 5000),
# plus a SETTLE_MS window after the last peer leaves (for a long soak: keep
# the host up with no peers left and show whether RSS comes back).
#
# Soak (T143-SYN-JJCNW): when SECONDS >= RSS_MIN_SOAK_S (default 600) the
# summary asserts the RSS curve is bounded: growth since t=60 s <=
# RSS_MAX_GROWTH_MB (default 8, allows the one-time +3-4 MiB allocator step),
# the largest single step <= the same bound, the tail window (last 10 minutes
# after the step) spans <= RSS_TAIL_SPAN_MB (default 2), and the tail has no
# upward drift (last half minus first half <= 1.5 MiB).
#
# Usage:
#   sh scripts/nm_scale_harness.sh                       # cap (100) clients, 20 s
#   CLIENTS=32 SECONDS=20 sh scripts/nm_scale_harness.sh
#   CHURN=0 sh scripts/nm_scale_harness.sh
#   PEERS_PER_PROC=20 sh scripts/nm_scale_harness.sh
#   AOI_RADIUS=25 sh scripts/nm_scale_harness.sh            # per-peer AOI + delta
#   AOI_RADIUS=25 DELTA=0 sh scripts/nm_scale_harness.sh    # AOI rows, no delta
#   CHURN=0 SECONDS=15 AOI_RADIUS=25 sh scripts/nm_scale_harness.sh  # queue timeout check
#   AOI_RADIUS=25 SECONDS=1800 PEERS_PER_PROC=25 MEM_EVERY_MS=5000 SETTLE_MS=20000 \
#     sh scripts/nm_scale_harness.sh                        # 30 min scoped soak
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
## Address the guests dial (default 127.0.0.1; set a non-loopback IP for a real
## network link; scale round 4 item 4, T145-SYN-4BFK9).
HOST_ADDR=${HOST_ADDR:-127.0.0.1}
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
## ROW_SHAPE=tick (T0G2YX-SYN-7KPCZ) drives the PRODUCTION tick door instead of
## the broadcast snapshot: rows are the state-tree diff's four slots
## (`path`, `old_hash`, `new_hash`, `value_bytes`) and each peer gets its own
## AOI slice through `NetworkManager.send_to_peer`. The host then reports the
## SAME payloads serialized with the wire codec (`tick_bytes_encoded_avg`) and
## without it (`tick_bytes_plain_avg`), so one run carries the before/after.
## VALUE_BYTES is the value blob's size (200 B default, near a real entity row).
ROW_SHAPE=${ROW_SHAPE:-state}
VALUE_BYTES=${VALUE_BYTES:-200}
## Soak RSS assertion thresholds (T143-SYN-JJCNW): active when SECONDS >=
## RSS_MIN_SOAK_S. RSS_MAX_GROWTH_MB bounds the total growth since t=60 s and
## the largest single 5 s step; RSS_TAIL_SPAN_MB bounds the span of the tail
## window (last 10 minutes after the step).
RSS_MAX_GROWTH_MB=${RSS_MAX_GROWTH_MB:-8}
RSS_TAIL_SPAN_MB=${RSS_TAIL_SPAN_MB:-2}
RSS_MIN_SOAK_S=${RSS_MIN_SOAK_S:-600}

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
echo "[nmscale] port=$PORT host_addr=$HOST_ADDR cap=$CAP clients=$CLIENTS seconds=$SECONDS_RUN churn=$CHURN overcap=$OVERCAP peers_per_proc=$PEERS_PER_PROC aoi_radius=$AOI_RADIUS delta=$DELTA row_shape=$ROW_SHAPE value_bytes=$VALUE_BYTES rss_max_growth_mb=$RSS_MAX_GROWTH_MB rss_tail_span_mb=$RSS_TAIL_SPAN_MB rss_min_soak_s=$RSS_MIN_SOAK_S"

"$GODOT_BIN" --headless --path "$GAME_DIR" --script res://tests/support/nm_scale_host.gd \
	-- --port="$PORT" --clients="$CLIENTS" --hold="$HOLD" \
	--mem_every_ms="$MEM_EVERY_MS" --settle_ms="$SETTLE_MS" \
	--aoi_radius="$AOI_RADIUS" --delta="$DELTA" \
	--row_shape="$ROW_SHAPE" --value_bytes="$VALUE_BYTES" \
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
		-- --port="$PORT" --host="$HOST_ADDR" --index="$INDEX" --peers="$THIS" --seconds="$SECONDS_RUN" --churn="$CHURN" --stagger_ms="$STAGGER_MS" \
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
		-- --port="$PORT" --host="$HOST_ADDR" --index="overcap" --peers=1 --seconds=6 --churn=0 --overcap=1 --wait_file="$OVERCAP_READY" \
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

python3 - "$HOST_LOG" "$LOG_DIR/nm_scale_client.$STAMP" "$CAP" "$CLIENTS" "$SECONDS_RUN" "$OVERCAP" "$CHURN" "$RSS_MAX_GROWTH_MB" "$RSS_TAIL_SPAN_MB" "$RSS_MIN_SOAK_S" "$HOST_ADDR" <<'PY'
import glob
import re
import sys

host_log, client_prefix, clients, seconds = (
    sys.argv[1], sys.argv[2], int(sys.argv[4]), float(sys.argv[5]))
cap = int(sys.argv[3])
overcap = sys.argv[6] == "1"
churn_on = sys.argv[7] == "1"
rss_max_growth_mb = float(sys.argv[8])
rss_tail_span_mb = float(sys.argv[9])
rss_min_soak_s = float(sys.argv[10])
host_addr = sys.argv[11]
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
rtt_samples_total = sum(int(num(r, "rtt_samples", 0)) for r in client_rows)
rtt_p50 = max([num(r, "rtt_p50_ms", -1) for r in client_rows] or [-1])
rtt_p99 = max([num(r, "rtt_p99_ms", -1) for r in client_rows] or [-1])
rtt_max = max([num(r, "rtt_max_ms", -1) for r in client_rows] or [-1])
loss_max = max([num(r, "enet_loss_pct_max", 0) for r in client_rows] or [0])
check(rtt_samples_total > 0 and rtt_p50 >= 0,
      "guests measured ENet RTT samples over the link",
      "(rtt_samples=%d p50=%.3f p99=%.3f max=%.3f ms)" % (
          rtt_samples_total, rtt_p50, rtt_p99, rtt_max))
check(num(host, "bytes_per_tick_peak", 0) > 0 and num(host, "bytes_sent", 0) > 0,
      "the host queued a positive number of bytes",
      "(bytes_per_tick_peak=%s bytes_sent=%s)" % (
          host.get("bytes_per_tick_peak"), host.get("bytes_sent")))
if host.get("mode") == "tick":
    # The metric this mode gates: the SAME payloads serialized with the wire
    # codec (what goes out) against the bare form (what went out before it).
    check(num(host, "tick_bytes_encoded_avg", 0) > 0,
          "the tick door reported encoded bytes per sampled tick",
          "(tick_bytes_encoded_avg=%s samples=%s)" % (
              host.get("tick_bytes_encoded_avg"), host.get("tick_samples")))
    check(0 < num(host, "tick_bytes_encoded_avg", 0) < num(host, "tick_bytes_plain_avg", 0),
          "the wire codec sends fewer bytes than the plain form on the same payloads",
          "(encoded %s vs plain %s per sampled tick)" % (
              host.get("tick_bytes_encoded_avg"), host.get("tick_bytes_plain_avg")))
if host.get("mode") in ("aoi", "aoi_delta"):
    check(num(host, "bytes_per_tick_peak", 0) < num(host, "full_broadcast_bytes_per_tick", 0),
          "AOI/delta scoping sends fewer bytes per tick than full broadcast",
          "(peak %s vs full %s)" % (
              host.get("bytes_per_tick_peak"), host.get("full_broadcast_bytes_per_tick")))

queue_timeout_ms = num(host, "join_queue_timeout_ms", 2000)
if overcap:
    check(len(overcap_rows) == 1, "the over-cap peer reported a result",
          "(got %d)" % len(overcap_rows))
    full_line = "server full (%d players)" % cap
    if overcap_rows:
        row = overcap_rows[0]
        check(row.get("overcap_connected") == "1",
              "the over-cap peer connected at the socket and met the join queue",
              "(connected=%s refused=%s admitted_attempts=%s wait_ms_max=%s)" % (
                  row.get("overcap_connected"), row.get("overcap_refused"),
                  row.get("overcap_admitted_attempts"), row.get("overcap_wait_ms_max")))
        wait_ms = num(row, "overcap_wait_ms_max", 0)
        if not churn_on:
            check(row.get("overcap_refused") == "1"
                  and int(num(row, "overcap_admitted_attempts", 0)) == 0,
                  "a queued guest at the stationary cap was refused on timeout, never admitted",
                  "(refused=%s admitted_attempts=%s wait_ms_max=%s)" % (
                      row.get("overcap_refused"), row.get("overcap_admitted_attempts"),
                      row.get("overcap_wait_ms_max")))
            check(int(num(host, "queue_refused_timeout", 0)) >= 1,
                  "the host recorded a join-queue timeout refusal",
                  "(queue_refused_timeout=%s)" % host.get("queue_refused_timeout"))
            check(wait_ms >= queue_timeout_ms - 500 and wait_ms <= queue_timeout_ms + 3000,
                  "the refusal came after the bounded queue wait (about %d ms)" % int(queue_timeout_ms),
                  "(overcap_wait_ms_max=%s)" % row.get("overcap_wait_ms_max"))
        else:
            check(int(num(row, "overcap_admitted_attempts", 0)) >= 1,
                  "a queued over-cap peer got a freed churn seat (admitted only under the cap)",
                  "(admitted_attempts=%s wait_ms_max=%s)" % (
                      row.get("overcap_admitted_attempts"), row.get("overcap_wait_ms_max")))
            check(int(num(host, "queue_promoted", 0)) >= 1,
                  "the host promoted a waiting peer from the join queue into a freed seat",
                  "(queue_promoted=%s queue_queued=%s)" % (
                      host.get("queue_promoted"), host.get("queue_queued")))
    if (not churn_on or int(num(host, "queue_refused_timeout", 0)) >= 1
            or int(num(host, "queue_refused_full", 0)) >= 1):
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
if host.get("mode") == "tick":
    enc = num(host, "tick_bytes_encoded_avg", 0)
    plain = num(host, "tick_bytes_plain_avg", 1)
    print("[nmscale] tick wire: row_shape=%s value_bytes=%s samples=%s encoded_avg=%s plain_avg=%s encoded_max=%s plain_max=%s ratio=%.3f encoded_mb_s=%.2f plain_mb_s=%.2f tick_send_p50_ms=%.2f tick_send_p99_ms=%.2f" % (
        host.get("row_shape"), host.get("value_bytes"), host.get("tick_samples"),
        host.get("tick_bytes_encoded_avg"), host.get("tick_bytes_plain_avg"),
        host.get("tick_bytes_encoded_max"), host.get("tick_bytes_plain_max"),
        (float(enc) / plain) if plain else 0.0,
        enc * 20.0 / (1024.0 * 1024.0), plain * 20.0 / (1024.0 * 1024.0),
        num(host, "tick_send_p50_us") / 1000.0, num(host, "tick_send_p99_us") / 1000.0))
print("[nmscale] join queue: queued=%s promoted=%s refused_timeout=%s refused_full=%s peak=%s max=%s timeout_ms=%s" % (
    host.get("queue_queued"), host.get("queue_promoted"),
    host.get("queue_refused_timeout"), host.get("queue_refused_full"),
    host.get("queue_peak"), host.get("queue_max"), host.get("join_queue_timeout_ms")))
if overcap_rows:
    _oc = overcap_rows[0]
    print("[nmscale] overcap: connected=%s refused=%s admitted_attempts=%s wait_ms_max=%s" % (
        _oc.get("overcap_connected"), _oc.get("overcap_refused"),
        _oc.get("overcap_admitted_attempts"), _oc.get("overcap_wait_ms_max")))
guest_cpu_total = sum(int(num(r, "cpu_ms", 0)) for r in client_rows)
print("[nmscale] guest cpu: total_ms=%d per_proc_ms=%s" % (
    guest_cpu_total, ",".join(str(r.get("cpu_ms")) for r in client_rows)))
print("[nmscale] host memory/cpu: rss_kb=%s rss_peak_kb=%s cpu_ms=%s wall_ms=%s" % (
    host.get("rss_kb"), host.get("rss_peak_kb"), host.get("cpu_ms"), host.get("wall_ms")))
print("[nmscale] host join/tick gaps: first_join_ms=%s last_join_ms=%s tick_gap_max_ms=%.2f" % (
    host.get("first_join_ms"), host.get("last_join_ms"), num(host, "tick_gap_max_us") / 1000.0))
mem_lines = [l for l in host_text.splitlines() if l.startswith("HOST MEM ")]
print("[nmscale] host mem curve: samples=%d" % len(mem_lines))
mem_series = []
for line in mem_lines:
    row = kv(line)
    mem_series.append((num(row, "t", 0.0), num(row, "rss_kb", 0.0)))
    print("[nmscale] host mem t=%ss rss_mb=%.1f hwm_mb=%.1f live=%s joins=%s leaves=%s ticks=%s" % (
        row.get("t"), num(row, "rss_kb") / 1024.0, num(row, "hwm_kb") / 1024.0,
        row.get("live"), row.get("joins"), row.get("leaves"), row.get("ticks")))
if seconds >= rss_min_soak_s:
    samples = [(t, rss) for (t, rss) in mem_series if rss > 0]
    check(len(samples) >= 30,
          "the soak memory curve has at least 30 samples",
          "(%d samples over %.0f s)" % (len(samples), seconds))
    if samples:
        base_t, base_rss = samples[0]
        for t, rss in samples:
            if t >= 60000.0:
                base_t, base_rss = t, rss
                break
        max_rss = max(rss for _, rss in samples)
        last_rss = samples[-1][1]
        growth_mb = (max_rss - base_rss) / 1024.0
        step_mb = 0.0
        step_t = 0.0
        for idx in range(1, len(samples)):
            delta_mb = (samples[idx][1] - samples[idx - 1][1]) / 1024.0
            if delta_mb > step_mb:
                step_mb = delta_mb
                step_t = samples[idx][0] / 1000.0
        tail_start_s = max(step_t + 60.0, seconds - 600.0)
        if tail_start_s > seconds - 120.0:
            tail_start_s = max(0.0, seconds - 600.0)
        tail = [(t, rss) for (t, rss) in samples if t / 1000.0 >= tail_start_s]
        if len(tail) < 4:
            tail = samples[-min(10, len(samples)):]
            tail_start_s = tail[0][0] / 1000.0
        tail_rs = [rss for _, rss in tail]
        tail_span_mb = (max(tail_rs) - min(tail_rs)) / 1024.0
        half = max(1, len(tail_rs) // 2)
        tail_first_mb = (sum(tail_rs[:half]) / float(half)) / 1024.0
        tail_last_mb = (sum(tail_rs[half:]) / float(max(1, len(tail_rs) - half))) / 1024.0
        drift_mb = tail_last_mb - tail_first_mb
        print("[nmscale] rss: samples=%d base_mb=%.2f (t=%.0fs) max_mb=%.2f last_mb=%.2f growth_mb=%.2f step_mb=%.2f step_t=%.0fs tail_from=%.0fs tail_span_mb=%.2f tail_first_mb=%.2f tail_last_mb=%.2f drift_mb=%.2f" % (
            len(samples), base_rss / 1024.0, base_t / 1000.0, max_rss / 1024.0,
            last_rss / 1024.0, growth_mb, step_mb, step_t, tail_start_s,
            tail_span_mb, tail_first_mb, tail_last_mb, drift_mb))
        check(growth_mb <= rss_max_growth_mb,
              "RSS stays bounded: growth %.2f MiB <= %.1f MiB since t=%.0f s" % (
                  growth_mb, rss_max_growth_mb, base_t / 1000.0),
              "(max %.2f MiB, base %.2f MiB, last %.2f MiB)" % (
                  max_rss / 1024.0, base_rss / 1024.0, last_rss / 1024.0))
        check(step_mb <= rss_max_growth_mb,
              "RSS has no single step over %.1f MiB (largest %.2f MiB at t=%.0f s)" % (
                  rss_max_growth_mb, step_mb, step_t))
        check(tail_span_mb <= rss_tail_span_mb,
              "RSS is flat after the one-time step: tail span %.2f MiB <= %.1f MiB" % (
                  tail_span_mb, rss_tail_span_mb),
              "(tail from t=%.0f s, %d samples)" % (tail_start_s, len(tail)))
        check(drift_mb <= 1.5,
              "no upward RSS drift in the tail: last half minus first half %.2f MiB <= 1.5 MiB" % drift_mb,
              "(first %.2f MiB, last %.2f MiB)" % (tail_first_mb, tail_last_mb))
print("[nmscale] guest link: host_addr=%s rtt_p50_ms=%.3f rtt_p99_ms=%.3f rtt_max_ms=%.3f rtt_samples=%d enet_loss_pct_max=%.2f" % (
    host_addr, rtt_p50, rtt_p99, rtt_max, rtt_samples_total, loss_max))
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
