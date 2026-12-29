#!/bin/sh
# net_scale_harness.sh -- the N-client headless load harness.
#
# One host Godot process (tests/net_scale_host.gd) serves real NetSession
# guests, each in its OWN OS process (tests/net_scale_client.gd), over ENet on
# 127.0.0.1. The harness loads the session door up to its real cap
# (NetSession.MAX_CLIENTS, read from the source; default CLIENTS=7), drives a
# movement + action loop for SECONDS, and records per-client handshake time,
# state snapshots, missed ticks, movement refusals, intent ack latency
# (p50/p99/max), intent refusals / unacknowledged intents, and close reasons.
#
# With OVERCAP=1 (default) a guest past the cap is started only after the host
# reports HOST FULL. It must be REFUSED BY NAME ("session full (N clients)"),
# never dropped silently -- the negative control.
#
# Usage:
#   sh scripts/net_scale_harness.sh                    # cap (7) clients, 12 s
#   CLIENTS=4 SECONDS=30 sh scripts/net_scale_harness.sh
#   OVERCAP=0 sh scripts/net_scale_harness.sh
#   KEEP_LOGS=1 sh scripts/net_scale_harness.sh        # leave logs in place
#
# Exit 0 only when every check passes. A failure prints a line starting with
# `REFUSED:` that names the reason.
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
GAME_DIR="$ROOT_DIR/game"
GODOT_BIN=${GODOT_BIN:-godot}
SECRET=${SECRET:-lion}
SECONDS_RUN=${SECONDS:-12}
OVERCAP=${OVERCAP:-1}
STAMP=$$
LOG_DIR=${TMPDIR:-/tmp}
HOST_LOG="$LOG_DIR/net_scale_host.$STAMP.log"

# The cap is the source's number, never a second copy typed here.
CAP=$(python3 - "$ROOT_DIR/game/core/net/net_session.gd" <<'PY'
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
m = re.search(r"^const MAX_CLIENTS:\s*int\s*=\s*(\d+)", text, re.M)
if not m:
    raise SystemExit("net_scale_harness: cannot read NetSession.MAX_CLIENTS from %s" % sys.argv[1])
print(m.group(1))
PY
) || { echo "REFUSED: cannot read the session cap from net_session.gd"; exit 1; }
CLIENTS=${CLIENTS:-$CAP}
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
		rm -f "$HOST_LOG" "$LOG_DIR"/net_scale_client."$STAMP".*.log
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
	refuse "CLIENTS=$CLIENTS is outside 1..$CAP (NetSession.MAX_CLIENTS); set OVERCAP=1 to prove the over-cap refusal"
fi
if [ "$OVERCAP" = "1" ] && [ "$CLIENTS" -ne "$CAP" ]; then
	refuse "OVERCAP=1 needs the session loaded to its cap (CLIENTS=$CLIENTS, cap=$CAP); use OVERCAP=0 below the cap"
fi

free_port() {
	python3 - <<'PY'
import socket
for port in range(18260, 18361):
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

# PORT may be set by a caller running several instances side by side.
if [ -z "${PORT:-}" ]; then
	PORT=$(free_port) || refuse "no free UDP port in 18260-18360"
fi
HOLD=$((SECONDS_RUN + 40))
echo "[nscale] port=$PORT cap=$CAP clients=$CLIENTS seconds=$SECONDS_RUN overcap=$OVERCAP"

"$GODOT_BIN" --headless --path "$GAME_DIR" --script res://tests/support/net_scale_host.gd \
	-- --port="$PORT" --secret="$SECRET" --clients="$CLIENTS" --hold="$HOLD" \
	>"$HOST_LOG" 2>&1 &
HOST_PID=$!
wait_line "$HOST_LOG" "$HOST_PID" '^HOST READY ' 250 || refuse "the host never printed HOST READY within 25 s"

for i in $(seq 0 $((CLIENTS - 1))); do
	LOG="$LOG_DIR/net_scale_client.$STAMP.$i.log"
	"$GODOT_BIN" --headless --path "$GAME_DIR" --script res://tests/support/net_scale_client.gd \
		-- --port="$PORT" --secret="$SECRET" --agent="guest$i" --seconds="$SECONDS_RUN" \
		>"$LOG" 2>&1 &
	CLIENT_PIDS="$CLIENT_PIDS $!"
done

if [ "$OVERCAP" = "1" ]; then
	# Start the over-cap guest only once the session really is at its cap, so
	# the refusal cannot be a race with boot order.
	wait_line "$HOST_LOG" "$HOST_PID" '^HOST FULL ' 250 || refuse "the host never reached its cap (no HOST FULL line)"
	LOG="$LOG_DIR/net_scale_client.$STAMP.overcap.log"
	"$GODOT_BIN" --headless --path "$GAME_DIR" --script res://tests/support/net_scale_client.gd \
		-- --port="$PORT" --secret="$SECRET" --agent="guest_overcap" --seconds="2" \
		>"$LOG" 2>&1 &
	CLIENT_PIDS="$CLIENT_PIDS $!"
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

python3 - "$HOST_LOG" "$LOG_DIR/net_scale_client.$STAMP" "$CAP" "$CLIENTS" "$OVERCAP" <<'PY'
import glob
import re
import sys

host_log, client_prefix, cap, clients, overcap = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), sys.argv[5] == "1"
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

clients_rows = []
overcap_rows = []
for path in sorted(glob.glob(client_prefix + ".*.log")):
    text = read(path)
    line = first_line(text, "CLIENT RESULT ")
    if line is None:
        print("REFUSED: client log %s holds no CLIENT RESULT line" % path)
        print(text[-1500:])
        sys.exit(1)
    row = kv(line)
    if row.get("agent") == "guest_overcap":
        overcap_rows.append(row)
    else:
        clients_rows.append(row)

clients_rows.sort(key=lambda r: r.get("agent", ""))
joined = [r for r in clients_rows if r.get("joined") == "1"]
refused_clients = [r for r in clients_rows if r.get("refused") == "1"]

check(len(clients_rows) == clients,
      "all %d guest processes reported a result" % clients, "(got %d)" % len(clients_rows))
check(len(joined) == clients and not refused_clients,
      "all %d guests joined the session" % clients,
      "(joined %d, refused %d)" % (len(joined), len(refused_clients)))
check(int(num(host, "peak_peers", 0)) == clients,
      "the host's peak peer count equals the %d loaded clients" % clients,
      "(peak %s)" % host.get("peak_peers"))
check(int(num(host, "joined_seen", 0)) == clients,
      "the host saw exactly %d distinct peers join" % clients,
      "(joined_seen %s)" % host.get("joined_seen"))

if overcap:
    check(len(overcap_rows) == 1, "the over-cap guest reported a result",
          "(got %d)" % len(overcap_rows))
    if overcap_rows:
        row = overcap_rows[0]
        reason = row.get("reason", "")
        check(row.get("refused") == "1" and row.get("joined") == "0",
              "the over-cap guest was refused, not admitted",
              "(joined=%s refused=%s)" % (row.get("joined"), row.get("refused")))
        check("session full" in reason and "net refused" in reason,
              "the over-cap guest was refused by name", "(%s)" % reason)
    check(int(num(host, "refusals_sent", 0)) >= 1,
          "the host counted the named refusal it sent",
          "(refusals_sent %s, last_refusal %s)" % (host.get("refusals_sent"), host.get("last_refusal")))
    check("session full" in host.get("last_refusal", ""),
          "the host's last refusal names the full session", "(%s)" % host.get("last_refusal"))

for row in joined:
    agent = row.get("agent", "?")
    check(row.get("state_ok") == "1", "%s received its own body in state" % agent)
    check(int(num(row, "intents_ok", 0)) >= 1, "%s got at least one intent acknowledged" % agent,
          "(ok %s / sent %s)" % (row.get("intents_ok"), row.get("intents_sent")))
    check(int(num(row, "intents_refused", 0)) == 0, "%s had no intent refused" % agent,
          "(refused %s%s)" % (row.get("intents_refused"),
                              " " + row.get("last_intent_error", "") if row.get("last_intent_error") else ""))
    check(int(num(row, "intents_unacked", 0)) == 0, "%s had no unacknowledged intent (dropped message)" % agent,
          "(unacked %s)" % row.get("intents_unacked"))

# ---- the numbers, for the receipt ----------------------------------------
def totals(key):
    return sum(int(num(r, key, 0)) for r in joined)

def avg(key):
    vals = [num(r, key) for r in joined if num(r, key) >= 0]
    return sum(vals) / len(vals) if vals else -1.0

def worst(key):
    vals = [int(num(r, key, 0)) for r in joined]
    return max(vals) if vals else 0

print("[nscale] cap=%d clients=%d overcap=%s snapshot_interval_ms=%.0f" % (cap, clients, overcap, 1000.0 / 20.0))
print("[nscale] host peak_peers=%s joined_seen=%s refusals_sent=%s tick=%s rss_kb=%s rss_peak_kb=%s" % (
    host.get("peak_peers"), host.get("joined_seen"), host.get("refusals_sent"), host.get("ticks"),
    host.get("rss_kb"), host.get("rss_peak_kb")))
print("[nscale] handshake_ms avg=%.1f max=%d | ack_ms avg_p50=%.1f avg_p99=%.1f worst_p99=%d worst_max=%d" % (
    avg("handshake_ms"), worst("handshake_ms"), avg("ack_p50_ms"), avg("ack_p99_ms"),
    worst("ack_p99_ms"), worst("ack_max_ms")))
print("[nscale] per-client: agent joined handshake_ms snapshots missed_ticks max_tick_gap moves_sent moves_refused intents_sent intents_ok intents_refused intents_unacked ack_p50 ack_p99 ack_max rss_kb")
for row in clients_rows:
    print("           %s joined=%s handshake_ms=%s snapshots=%s missed_ticks=%s max_tick_gap=%s moves_sent=%s moves_refused=%s intents_sent=%s intents_ok=%s intents_refused=%s intents_unacked=%s ack_p50=%s ack_p99=%s ack_max=%s rss_kb=%s" % (
        row.get("agent"), row.get("joined"), row.get("handshake_ms"), row.get("snapshots"),
        row.get("missed_ticks"), row.get("max_tick_gap"), row.get("moves_sent"), row.get("moves_refused"),
        row.get("intents_sent"), row.get("intents_ok"), row.get("intents_refused"), row.get("intents_unacked"),
        row.get("ack_p50_ms"), row.get("ack_p99_ms"), row.get("ack_max_ms"), row.get("rss_kb")))
print("[nscale] totals: snapshots=%d missed_ticks=%d moves_sent=%d moves_refused=%d intents_sent=%d intents_ok=%d intents_refused=%d intents_unacked=%d" % (
    totals("snapshots"), totals("missed_ticks"), totals("moves_sent"), totals("moves_refused"),
    totals("intents_sent"), totals("intents_ok"), totals("intents_refused"), totals("intents_unacked")))
first_move_refusal = next((r.get("last_move_error", "") for r in clients_rows if r.get("last_move_error")), "")
if first_move_refusal:
    print("[nscale] first movement refusal: %s" % first_move_refusal)

if FAIL:
    print("REFUSED: %d check(s) failed: %s" % (len(FAIL), ", ".join(FAIL)))
    sys.exit(1)
print("NET SCALE HARNESS: PASS")
PY
