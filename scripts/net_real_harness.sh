#!/bin/sh
# net_real_harness.sh -- real-network ENet harness (scale round 4 item 4,
# T145-SYN-4BFK9).
#
# Measures round-trip time (ENet's own peer RTT statistic, sampled from the
# guest peers), ENet retransmits counted on the wire by a UDP relay in front
# of the host, and join/connect pacing over a non-loopback link.
#
# Why a relay: Godot's ENetPacketPeer has RTT and packet-loss statistics but
# no retransmit counter. scripts/enet_udp_relay.py forwards every datagram
# unchanged from the guest side to the ENet host and parses the ENet command
# stream to count duplicate reliable commands (real ENet retransmits). The
# ENet host itself listens on PORT (all interfaces) on the host runner; only
# the relay port(s) face the guest.
#
# Modes (first argument):
#   both   Self-test on one machine over a NON-loopback address. The relay
#          listens on LISTEN_ADDR:RELAY_PORT and forwards to 127.0.0.1:PORT;
#          guests dial HOST_ADDR:RELAY_PORT. HOST_ADDR must not be 127.*.
#          Example (this runner): HOST_ADDR=10.90.253.90 CLIENTS=8 \
#            sh scripts/net_real_harness.sh both
#   host   Host side for a two-runner (real internet) run. Starts relay(s)
#          on LISTEN_ADDR:RELAY_PORT.. and the ENet host on PORT.
#   guest  Guest side for a two-runner run. Guests dial HOST_ADDR:RELAY_PORT.
#
# Exact two-runner commands (replace HOST_PUBLIC_IP with the host runner's
# public IPv4; open RELAY_PORT..RELAY_PORT+N-1 UDP inbound on the host runner:
# N = ceil(CLIENTS / PEERS_PER_PROC), default 100/25 = 4 ports; outbound UDP
# from the guest runner; ENet PORT stays local to the host runner):
#   Host runner:
#     CLIENTS=100 PEERS_PER_PROC=25 RELAY_PORT=19000 SECONDS=30 \
#       HOST_ADDR=HOST_PUBLIC_IP sh scripts/net_real_harness.sh host
#   Guest runner:
#     HOST_ADDR=HOST_PUBLIC_IP RELAY_PORT=19000 CLIENTS=100 PEERS_PER_PROC=25 \
#       SECONDS=30 CHURN=0 STAGGER_MS=0 sh scripts/net_real_harness.sh guest
# The host command prints `[netreal] HOST SIDE READY host_addr=... port=...
# relay_port=... relay_ports=...`; start the guest command after that line.
# Both sides use the same CLIENTS, PEERS_PER_PROC, SECONDS and RELAY_PORT.
# The host exits when every expected client joined and then left (quiet
# window) and prints the host + relay summary (join pacing from the host,
# retransmits and packets from the relay). The guest prints RTT and join
# pacing from the guests and exits PASS when all joins complete with zero
# failures. The host summary needs the guest to finish before it can PASS.
#
# Environment: CLIENTS (default 8, 1..100), PEERS_PER_PROC (default 25),
# SECONDS (default 12), CHURN (default 0), STAGGER_MS (default 0),
# AOI_RADIUS (default 25), DELTA (default 1), HOST_ADDR (guest dial address;
# both mode auto-detects a non-loopback IPv4), LISTEN_ADDR (default 0.0.0.0),
# PORT (host ENet UDP port; local to host runner; auto-free when unset),
# RELAY_PORT (public relay UDP base port; auto-free when unset),
# RELAY_DROP_FIRST (default 0; self-test only: drop the first datagram that
# carries a reliable command so ENet must retransmit it), MEM_EVERY_MS
# (default 5000), LOG_DIR/TMPDIR, KEEP_LOGS, GODOT_BIN.
#
# Note: the guest process count is ceil(CLIENTS / PEERS_PER_PROC); guest
# process i dials RELAY_PORT+i and host relay i listens on RELAY_PORT+i. A
# forced drop proves the relay really counts an ENet retransmit; without it
# a clean local link should show 0 retransmits. A local non-loopback run is
# NOT a real internet link: real-link numbers only come from the two-runner
# commands above.
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
GAME_DIR="$ROOT_DIR/game"
GODOT_BIN=${GODOT_BIN:-godot}
MODE=${1:-both}
CLIENTS=${CLIENTS:-8}
PEERS_PER_PROC=${PEERS_PER_PROC:-25}
SECONDS_RUN=${SECONDS:-12}
CHURN=${CHURN:-0}
STAGGER_MS=${STAGGER_MS:-0}
AOI_RADIUS=${AOI_RADIUS:-25}
DELTA=${DELTA:-1}
HOST_ADDR=${HOST_ADDR:-}
LISTEN_ADDR=${LISTEN_ADDR:-0.0.0.0}
RELAY_DROP_FIRST=${RELAY_DROP_FIRST:-0}
MEM_EVERY_MS=${MEM_EVERY_MS:-5000}
KEEP_LOGS=${KEEP_LOGS:-0}
STAMP=$$
LOG_DIR=${TMPDIR:-/tmp}
HOST_LOG="$LOG_DIR/netreal_host.$STAMP.log"
HOST_PID=""
CLIENT_PIDS=""
RELAY_PIDS=""

cleanup() {
	# Kill by explicit PID only, never by pattern: another chat may share this box.
	for pid in $CLIENT_PIDS $RELAY_PIDS "$HOST_PID"; do
		if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
			kill "$pid" 2>/dev/null || true
		fi
	done
	if [ "${KEEP_LOGS:-0}" != "1" ]; then
		rm -f "$HOST_LOG" \
			"$LOG_DIR"/netreal_client."$STAMP".*.log \
			"$LOG_DIR"/netreal_relay."$STAMP".*.log \
			"$LOG_DIR"/netreal_relay."$STAMP".*.result
	fi
}
trap cleanup EXIT

refuse() {
	echo "REFUSED: $1"
	for f in "$HOST_LOG" "$LOG_DIR"/netreal_relay."$STAMP".0.log "$LOG_DIR"/netreal_client."$STAMP".0.log; do
		if [ -f "$f" ]; then
			echo "--- $(basename "$f") ---"
			tail -n 15 "$f"
		fi
	done
	exit 1
}

case "$MODE" in
	both|host|guest) ;;
	*) refuse "mode must be both, host or guest (got '$MODE')" ;;
esac
case "$CLIENTS" in ''|*[!0-9]*) refuse "CLIENTS must be a positive integer (got '$CLIENTS')" ;; esac
case "$PEERS_PER_PROC" in ''|*[!0-9]*) refuse "PEERS_PER_PROC must be a positive integer (got '$PEERS_PER_PROC')" ;; esac
case "$SECONDS_RUN" in ''|*[!0-9]*) refuse "SECONDS must be a positive integer (got '$SECONDS_RUN')" ;; esac
case "$STAGGER_MS" in ''|*[!0-9]*) refuse "STAGGER_MS must be a non-negative integer (got '$STAGGER_MS')" ;; esac

CAP=$(python3 - "$ROOT_DIR/game/core/autoload/network_manager.gd" <<'PY'
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
m = re.search(r"^var MAX_PLAYERS:\s*int\s*=\s*(\d+)", text, re.M)
if not m:
    raise SystemExit("cannot read NetworkManager.MAX_PLAYERS from %s" % sys.argv[1])
print(m.group(1))
PY
) || refuse "cannot read the transport cap from network_manager.gd"
if [ "$CLIENTS" -lt 1 ] || [ "$CLIENTS" -gt "$CAP" ]; then
	refuse "CLIENTS=$CLIENTS is outside 1..$CAP (NetworkManager.MAX_PLAYERS)"
fi
if [ "$PEERS_PER_PROC" -lt 1 ]; then
	refuse "PEERS_PER_PROC must be >= 1 (got $PEERS_PER_PROC)"
fi
if [ "$SECONDS_RUN" -lt 1 ]; then
	refuse "SECONDS must be >= 1 (got $SECONDS_RUN)"
fi
if [ ! -f "$ROOT_DIR/scripts/enet_udp_relay.py" ]; then
	refuse "missing scripts/enet_udp_relay.py"
fi
if [ ! -d "$GAME_DIR/.godot" ]; then
	refuse "no import cache at $GAME_DIR/.godot; run the test runner or --import once to warm it"
fi

detect_host_addr() {
	ip -4 addr show scope global 2>/dev/null | awk '/inet / { sub(/\/.*/, "", $2); if ($2 !~ /^127\./) { print $2; exit } }'
}

case "$HOST_ADDR" in
	'')
		if [ "$MODE" = "guest" ]; then
			refuse "guest mode needs HOST_ADDR (the host runner's reachable address)"
		fi
		HOST_ADDR=$(detect_host_addr || true)
		;;
esac
if [ "$MODE" = "both" ]; then
	case "$HOST_ADDR" in
		127.*|''|localhost) refuse "both mode needs a NON-loopback HOST_ADDR (got '$HOST_ADDR')" ;;
	esac
fi
if [ "$MODE" = "guest" ]; then
	case "$HOST_ADDR" in
		'') refuse "guest mode needs HOST_ADDR" ;;
	esac
	case "${RELAY_PORT:-}" in
		''|*[!0-9]*) refuse "guest mode needs RELAY_PORT (the host runner's relay UDP port)" ;;
	esac
fi

NPROCS=$(python3 - "$CLIENTS" "$PEERS_PER_PROC" <<'PY'
import math, sys
print(int(math.ceil(int(sys.argv[1]) / float(sys.argv[2]))))
PY
)

# Allocate local ports. Both/host need the ENet host port on 127.0.0.1 and
# NPROCS contiguous relay ports (public-facing). Print shell assignments.
alloc_ports() {
	python3 - "$1" "$2" "$3" <<'PY'
import random, socket, sys
need_host = sys.argv[1] == "1"
nrelay = int(sys.argv[2])
relay_base = sys.argv[3]

def try_bind(port):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.bind(("0.0.0.0", port))
        return s
    except OSError:
        s.close()
        return None

out = []
if need_host:
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("127.0.0.1", 0))
    out.append(s.getsockname()[1])
    s.close()
if relay_base:
    out.append(int(relay_base))
else:
    held = None
    for _ in range(200):
        base = random.randint(20000, 40000)
        socks = []
        ok = True
        for p in range(base, base + nrelay):
            s = try_bind(p)
            if s is None:
                ok = False
                break
            socks.append(s)
        if ok:
            held = (base, socks)
            break
        for s in socks:
            s.close()
    if held is None:
        raise SystemExit("no contiguous free relay ports")
    base, socks = held
    for s in socks:
        s.close()
    out.append(base)
print(" ".join(str(x) for x in out))
PY
}

if [ "$MODE" != "guest" ]; then
	if [ -z "${PORT:-}" ] && [ -z "${RELAY_PORT:-}" ]; then
		PORTS=$(alloc_ports 1 "$NPROCS" "") || refuse "could not allocate host/relay ports"
		PORT=$(echo "$PORTS" | cut -d' ' -f1)
		RELAY_PORT=$(echo "$PORTS" | cut -d' ' -f2)
	elif [ -z "${PORT:-}" ]; then
		PORTS=$(alloc_ports 1 "$NPROCS" "$RELAY_PORT") || refuse "could not allocate host port"
		PORT=$(echo "$PORTS" | cut -d' ' -f1)
	else
		if [ -z "${RELAY_PORT:-}" ]; then
			RELAY_PORT=$(alloc_ports 0 "$NPROCS" "") || refuse "could not allocate relay ports"
		fi
	fi
	case "$PORT" in ''|*[!0-9]*) refuse "bad PORT ('$PORT')" ;; esac
	case "$RELAY_PORT" in ''|*[!0-9]*) refuse "bad RELAY_PORT ('$RELAY_PORT')" ;; esac
fi

wait_line() {
	_wl_file=$1; _wl_pid=$2; _wl_pattern=$3; _wl_tries=$4; _wl_n=0
	while [ "$_wl_n" -lt "$_wl_tries" ]; do
		if grep -q "$_wl_pattern" "$_wl_file" 2>/dev/null; then
			return 0
		fi
		if ! kill -0 "$_wl_pid" 2>/dev/null; then
			return 1
		fi
		_wl_n=$((_wl_n + 1))
		sleep 0.1
	done
	return 1
}

DROP_ARG=""
if [ "$RELAY_DROP_FIRST" = "1" ]; then
	DROP_ARG="--drop-first-reliable"
fi

start_relays() {
	_i=0
	while [ "$_i" -lt "$NPROCS" ]; do
		_RPORT=$((RELAY_PORT + _i))
		_RLOG="$LOG_DIR/netreal_relay.$STAMP.$_i.log"
		_RRES="$LOG_DIR/netreal_relay.$STAMP.$_i.result"
		rm -f "$_RRES"
		python3 "$ROOT_DIR/scripts/enet_udp_relay.py" \
			--listen-host "$LISTEN_ADDR" --listen-port "$_RPORT" \
			--target-host 127.0.0.1 --target-port "$PORT" \
			--seconds "$((SECONDS_RUN + 150))" $DROP_ARG \
			--result-file "$_RRES" >"$_RLOG" 2>&1 &
		RELAY_PIDS="$RELAY_PIDS $!"
		_i=$((_i + 1))
	done
	_i=0
	for _pid in $RELAY_PIDS; do
		_RLOG="$LOG_DIR/netreal_relay.$STAMP.$_i.log"
		wait_line "$_RLOG" "$_pid" '^RELAY READY ' 100 || refuse "relay $_i never printed RELAY READY"
		_i=$((_i + 1))
	done
}

start_host() {
	"$GODOT_BIN" --headless --path "$GAME_DIR" --script res://tests/support/nm_scale_host.gd \
		-- --port="$PORT" --clients="$CLIENTS" --hold="$((SECONDS_RUN + 90))" \
		--mem_every_ms="$MEM_EVERY_MS" --settle_ms=0 \
		--aoi_radius="$AOI_RADIUS" --delta="$DELTA" \
		>"$HOST_LOG" 2>&1 &
	HOST_PID=$!
	wait_line "$HOST_LOG" "$HOST_PID" '^HOST READY ' 400 || refuse "the host never printed HOST READY within 40 s"
}

start_guests() {
	_i=0
	_remaining=$CLIENTS
	while [ "$_remaining" -gt 0 ]; do
		_this=$PEERS_PER_PROC
		if [ "$_this" -gt "$_remaining" ]; then _this=$_remaining; fi
		_CPORT=$((RELAY_PORT + _i))
		_CLOG="$LOG_DIR/netreal_client.$STAMP.$_i.log"
		"$GODOT_BIN" --headless --path "$GAME_DIR" --script res://tests/support/nm_scale_client.gd \
			-- --port="$_CPORT" --host="$HOST_ADDR" --index="$_i" --peers="$_this" \
			--seconds="$SECONDS_RUN" --churn="$CHURN" --stagger_ms="$STAGGER_MS" \
			>"$_CLOG" 2>&1 &
		CLIENT_PIDS="$CLIENT_PIDS $!"
		_remaining=$((_remaining - _this))
		_i=$((_i + 1))
	done
}

stop_relays() {
	for _pid in $RELAY_PIDS; do
		if [ -n "$_pid" ] && kill -0 "$_pid" 2>/dev/null; then
			kill "$_pid" 2>/dev/null || true
		fi
	done
	for _pid in $RELAY_PIDS; do
		wait "$_pid" 2>/dev/null || true
	done
	RELAY_PIDS=""
}

echo "[netreal] config: mode=$MODE clients=$CLIENTS peers_per_proc=$PEERS_PER_PROC procs=$NPROCS seconds=$SECONDS_RUN churn=$CHURN stagger_ms=$STAGGER_MS host_addr=$HOST_ADDR listen_addr=$LISTEN_ADDR relay_port=${RELAY_PORT:-} relay_ports=$NPROCS host_port=${PORT:-} drop_first=$RELAY_DROP_FIRST aoi_radius=$AOI_RADIUS delta=$DELTA"

if [ "$MODE" = "both" ]; then
	start_relays
	start_host
	start_guests
	for pid in $CLIENT_PIDS; do
		code=0
		wait "$pid" || code=$?
		if [ "$code" -ne 0 ]; then
			CLIENT_PIDS=""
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
	stop_relays
elif [ "$MODE" = "host" ]; then
	start_relays
	start_host
	echo "[netreal] HOST SIDE READY host_addr=$HOST_ADDR port=$PORT relay_port=$RELAY_PORT relay_ports=$NPROCS seconds=$SECONDS_RUN clients=$CLIENTS"
	HOST_CODE=0
	wait "$HOST_PID" || HOST_CODE=$?
	HOST_PID=""
	if [ "$HOST_CODE" -ne 0 ]; then
		refuse "the host exited $HOST_CODE"
	fi
	stop_relays
else
	start_guests
	for pid in $CLIENT_PIDS; do
		code=0
		wait "$pid" || code=$?
		if [ "$code" -ne 0 ]; then
			CLIENT_PIDS=""
			refuse "a client process exited $code"
		fi
	done
	CLIENT_PIDS=""
fi

python3 - "$MODE" "$HOST_LOG" "$LOG_DIR/netreal_client.$STAMP" "$LOG_DIR/netreal_relay.$STAMP" "$NPROCS" "$CLIENTS" "$SECONDS_RUN" "$CHURN" "$HOST_ADDR" "$RELAY_PORT" "$RELAY_DROP_FIRST" "$STAGGER_MS" "$AOI_RADIUS" "$DELTA" "$PEERS_PER_PROC" <<'PY'
import glob
import os
import re
import sys

(mode, host_log, client_prefix, relay_prefix, nprocs, clients, seconds, churn,
 host_addr, relay_port, drop_first, stagger_ms, aoi_radius, delta, ppp) = sys.argv[1:]
nprocs = int(nprocs)
clients = int(clients)
churn_on = churn == "1"
drop_first = drop_first == "1"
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


def refuse(msg, paths):
    print("REFUSED: " + msg)
    for path in paths:
        if os.path.exists(path):
            print("--- %s ---" % os.path.basename(path))
            print(read(path)[-1500:])
    sys.exit(1)


host = None
host_text = ""
if mode in ("both", "host"):
    if not os.path.exists(host_log):
        refuse("host log missing: %s" % host_log, [host_log])
    host_text = read(host_log)
    host_line = first_line(host_text, "HOST RESULT ")
    if host_line is None:
        refuse("the host log holds no HOST RESULT line", [host_log])
    host = kv(host_line)

client_rows = []
if mode in ("both", "guest"):
    for i in range(nprocs):
        path = "%s.%d.log" % (client_prefix, i)
        if not os.path.exists(path):
            refuse("client log missing: %s" % path, [path])
        text = read(path)
        line = first_line(text, "CLIENT RESULT ")
        if line is None:
            refuse("client log %s holds no CLIENT RESULT line" % path, [path, host_log])
        client_rows.append(kv(line))

relay_rows = []
if mode in ("both", "host"):
    for i in range(nprocs):
        path = "%s.%d.log" % (relay_prefix, i)
        if not os.path.exists(path):
            refuse("relay log missing: %s" % path, [path])
        text = read(path)
        line = first_line(text, "RELAY RESULT ")
        if line is None:
            refuse("relay log %s holds no RELAY RESULT line" % path, [path])
        relay_rows.append(kv(line))

# --- aggregate --------------------------------------------------------------
rtt_p50 = max([num(r, "rtt_p50_ms", -1) for r in client_rows] or [-1])
rtt_p99 = max([num(r, "rtt_p99_ms", -1) for r in client_rows] or [-1])
rtt_max = max([num(r, "rtt_max_ms", -1) for r in client_rows] or [-1])
rtt_samples = sum(int(num(r, "rtt_samples", 0)) for r in client_rows)
loss_max = max([num(r, "enet_loss_pct_max", 0) for r in client_rows] or [0])
join_p50 = max([num(r, "join_p50_ms", -1) for r in client_rows] or [-1])
join_p99 = max([num(r, "join_p99_ms", -1) for r in client_rows] or [-1])
join_max = max([num(r, "join_max_ms", -1) for r in client_rows] or [-1])
conn_p50 = max([num(r, "connect_p50_ms", -1) for r in client_rows] or [-1])
conn_p99 = max([num(r, "connect_p99_ms", -1) for r in client_rows] or [-1])
conn_max = max([num(r, "connect_max_ms", -1) for r in client_rows] or [-1])
g_joins = sum(int(num(r, "joins", 0)) for r in client_rows)
g_leaves = sum(int(num(r, "leaves", 0)) for r in client_rows)
g_failures = sum(int(num(r, "failures", 0)) for r in client_rows)
r_guest_packets = sum(int(num(r, "guest_packets", 0)) for r in relay_rows)
r_host_packets = sum(int(num(r, "host_packets", 0)) for r in relay_rows)
r_guest_bytes = sum(int(num(r, "guest_bytes", 0)) for r in relay_rows)
r_host_bytes = sum(int(num(r, "host_bytes", 0)) for r in relay_rows)
r_rel_guest = sum(int(num(r, "reliable_guest_to_host", 0)) for r in relay_rows)
r_rel_host = sum(int(num(r, "reliable_host_to_guest", 0)) for r in relay_rows)
r_retx = sum(int(num(r, "enet_retransmits", 0)) for r in relay_rows)
r_retx_guest = sum(int(num(r, "retransmit_guest_to_host", 0)) for r in relay_rows)
r_retx_host = sum(int(num(r, "retransmit_host_to_guest", 0)) for r in relay_rows)
r_unparsed = sum(int(num(r, "unparsed_packets", 0)) for r in relay_rows)
r_dropped = sum(int(num(r, "dropped_for_test", 0)) for r in relay_rows)

# --- checks -----------------------------------------------------------------
if mode in ("both", "host"):
    check(int(num(host, "peak_peers", 0)) == clients,
          "host peak live peers equals the %d loaded real clients" % clients,
          "(peak %s joins %s leaves %s)" % (host.get("peak_peers"), host.get("joins"), host.get("leaves")))
    check(int(num(host, "joins", 0)) >= clients,
          "host saw at least %d distinct joins" % clients,
          "(joins %s leaves %s)" % (host.get("joins"), host.get("leaves")))
    check(r_guest_packets > 0 and r_host_packets > 0,
          "relay forwarded ENet datagrams in both directions",
          "(guest->host %d pkts/%d B host->guest %d pkts/%d B)" % (
              r_guest_packets, r_guest_bytes, r_host_packets, r_host_bytes))
    check(r_rel_host > 0,
          "relay observed reliable ENet commands (host->guest state traffic)",
          "(reliable guest->host=%d host->guest=%d)" % (r_rel_guest, r_rel_host))
    if mode == "both":
        check(r_unparsed == 0,
              "every ENet datagram parsed cleanly on the relay",
              "(unparsed=%d)" % r_unparsed)

if mode in ("both", "guest"):
    check(len(client_rows) == nprocs,
          "every guest process reported a CLIENT RESULT",
          "(%d of %d)" % (len(client_rows), nprocs))
    check(all(int(num(r, "joins", 0)) >= 1 for r in client_rows),
          "every guest process completed at least one join")
    check(g_failures == 0, "no guest connect failures", "(failures %d)" % g_failures)
    if churn_on:
        check(g_joins >= clients and g_leaves > 0,
              "guest churn produced joins and leaves (%d clients)" % clients,
              "(joins %d leaves %d)" % (g_joins, g_leaves))
    else:
        check(g_joins == clients,
              "every one of the %d guest peers completed its join" % clients,
              "(joins %d leaves %d)" % (g_joins, g_leaves))
    check(join_p50 >= 0 and join_p99 >= 0 and join_max >= 0,
          "guest join pacing measured", "(p50 %.0f p99 %.0f max %.0f ms)" % (join_p50, join_p99, join_max))
    check(rtt_samples > 0 and rtt_p50 >= 0,
          "guests measured ENet RTT over the link",
          "(samples %d p50 %.3f p99 %.3f max %.3f ms)" % (rtt_samples, rtt_p50, rtt_p99, rtt_max))

if mode == "both":
    check(not host_addr.startswith("127.") and host_addr != "localhost",
          "the both-mode link used a non-loopback host address",
          "(host_addr=%s)" % host_addr)
    if drop_first:
        check(r_dropped >= 1 and r_retx >= 1,
              "SELF-TEST: forced drop produced ENet retransmits",
              "(dropped_for_test=%d enet_retransmits=%d guest->host=%d host->guest=%d)" % (
                  r_dropped, r_retx, r_retx_guest, r_retx_host))
        if r_retx >= 1:
            print("SELF-TEST: forced drop produced %d ENet retransmit(s)" % r_retx)
    else:
        check(r_retx == 0,
              "a clean local link showed 0 ENet retransmits",
              "(enet_retransmits=%d)" % r_retx)

# --- summary ----------------------------------------------------------------
print("[netreal] summary: mode=%s clients=%d procs=%d peers_per_proc=%s seconds=%.0f churn=%s host_addr=%s relay_port=%s relay_ports=%d drop_first=%s" % (
    mode, clients, nprocs, ppp, float(seconds), "on" if churn_on else "off",
    host_addr, relay_port, nprocs, "1" if drop_first else "0"))
print("[netreal] rtt: p50_ms=%.3f p99_ms=%.3f max_ms=%.3f samples=%d enet_loss_pct_max=%.2f" % (
    rtt_p50, rtt_p99, rtt_max, rtt_samples, loss_max))
print("[netreal] join pacing: join_p50_ms=%.0f join_p99_ms=%.0f join_max_ms=%.0f connect_p50_ms=%.0f connect_p99_ms=%.0f connect_max_ms=%.0f host_first_join_ms=%s host_last_join_ms=%s guest_joins=%d guest_leaves=%d guest_failures=%d" % (
    join_p50, join_p99, join_max, conn_p50, conn_p99, conn_max,
    (host or {}).get("first_join_ms", "-1"), (host or {}).get("last_join_ms", "-1"),
    g_joins, g_leaves, g_failures))
print("[netreal] enet relay: guest_packets=%d host_packets=%d guest_bytes=%d host_bytes=%d reliable_guest_to_host=%d reliable_host_to_guest=%d enet_retransmits=%d retransmit_guest_to_host=%d retransmit_host_to_guest=%d unparsed_packets=%d dropped_for_test=%d" % (
    r_guest_packets, r_host_packets, r_guest_bytes, r_host_bytes,
    r_rel_guest, r_rel_host, r_retx, r_retx_guest, r_retx_host, r_unparsed, r_dropped))
if host is not None:
    print("[netreal] host: ticks=%s tick_p50_ms=%.2f tick_p99_ms=%.2f tick_max_ms=%.2f tick_over_budget=%s rss_kb=%s cpu_ms=%s" % (
        host.get("ticks"), num(host, "tick_p50_us") / 1000.0,
        num(host, "tick_p99_us") / 1000.0, num(host, "tick_max_us") / 1000.0,
        host.get("tick_over_budget"), host.get("rss_kb"), host.get("cpu_ms")))

if FAIL:
    print("NET REAL HARNESS: FAIL (%d checks failed)" % len(FAIL))
    sys.exit(1)
print("NET REAL HARNESS: PASS")
PY
