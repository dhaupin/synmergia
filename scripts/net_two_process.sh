#!/bin/sh
# net_two_process.sh -- the two-process rung of the net proof.
#
# The one-process gate (`test_net_two_clients`) holds a host and a guest inside
# ONE Godot process. This script runs them as TWO OS processes that share only
# an ENet socket on 127.0.0.1, then compares what each process wrote down.
#
# What it proves, when it passes:
#   1. two distinct PIDs, two distinct logs, one port;
#   2. the handshake completes across the process boundary;
#   3. a nonce invented by THIS script, given to the host only, is read back by
#      the guest off the wire -- so the number crossed a process boundary;
#   4. the host walks its body 3 m and the guest's proxy body moves with it,
#      within the stated 0.15 m tolerance;
#   5. the negative control: a guest with the wrong secret is REFUSED BY NAME
#      across the same wire, so the positive run cannot pass vacuously.
#
# What it does NOT prove: two MACHINES (both processes share one kernel), and
# nothing about prediction of movement or about loot/quest authority.
#
# Usage:
#   sh scripts/net_two_process.sh            # prints both logs, exit 0 on pass
#   HOLD_SEC=12 sh scripts/net_two_process.sh
#   KEEP_LOGS=1 sh scripts/net_two_process.sh   # leave the logs in place
#
# Every failure prints a line that starts with `REFUSED:` and names the reason.
# Never a sleep-and-hope: the guest starts only after the host printed READY.
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
GAME_DIR="$ROOT_DIR/game"
GODOT_BIN=${GODOT_BIN:-godot}
SECRET=${SECRET:-lion}
# The host must outlive the guest's whole Godot boot, not just its handshake:
# a loaded box took ~6 s to reach the guest's first poll, so a 6 s hold made the
# control fail with a guest that never managed to connect.
HOLD_SEC=${HOLD_SEC:-12}
STAMP=$$
HOST_LOG=${TMPDIR:-/tmp}/net_two_process_host.$STAMP.log
GUEST_LOG=${TMPDIR:-/tmp}/net_two_process_guest.$STAMP.log
CTRL_HOST_LOG=${TMPDIR:-/tmp}/net_two_process_ctrl_host.$STAMP.log
CTRL_GUEST_LOG=${TMPDIR:-/tmp}/net_two_process_ctrl_guest.$STAMP.log
HOST_PID=""
GUEST_PID=""

cleanup() {
	# Kill by explicit PID, never by pattern: another chat may share this box.
	for pid in "$GUEST_PID" "$HOST_PID"; do
		if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
			kill "$pid" 2>/dev/null || true
		fi
	done
	if [ "${KEEP_LOGS:-0}" != "1" ]; then
		rm -f "$HOST_LOG" "$GUEST_LOG" "$CTRL_HOST_LOG" "$CTRL_GUEST_LOG"
	fi
}
trap cleanup EXIT

refuse() {
	echo "REFUSED: $1"
	if [ -f "$HOST_LOG" ]; then
		echo "--- host log ($HOST_LOG) ---"
		tail -n 20 "$HOST_LOG"
	fi
	if [ -f "$GUEST_LOG" ]; then
		echo "--- guest log ($GUEST_LOG) ---"
		tail -n 20 "$GUEST_LOG"
	fi
	if [ -f "$CTRL_GUEST_LOG" ]; then
		echo "--- control guest log ($CTRL_GUEST_LOG) ---"
		tail -n 20 "$CTRL_GUEST_LOG"
	fi
	exit 1
}

# A free UDP port in 18200-18300: ENet is UDP, so the bind test must be too.
free_port() {
	python3 - <<'PY'
import socket
for port in range(18200, 18301):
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

# Wait until a host log line says READY, or the host process is gone.
wait_ready() {
	i=0
	while [ "$i" -lt 250 ]; do
		if grep -q '^HOST READY ' "$1" 2>/dev/null; then
			return 0
		fi
		if ! kill -0 "$HOST_PID" 2>/dev/null; then
			return 1
		fi
		i=$((i + 1))
		sleep 0.1
	done
	return 1
}

PORT=$(free_port) || refuse "no free UDP port in 18200-18300"

# The nonce is invented HERE and handed to the host only. The guest must read
# it back off the wire, which is the cross-process evidence.
NONCE=$(od -An -N4 -tu4 /dev/urandom | tr -d ' \n')
[ -n "$NONCE" ] || refuse "could not invent a nonce"

if [ ! -d "$GAME_DIR/.godot" ]; then
	refuse "no import cache at $GAME_DIR/.godot; run the test runner once to warm it"
fi

echo "[net2] port=$PORT nonce=$NONCE hold=${HOLD_SEC}s"
echo "[net2] host log $HOST_LOG"
echo "[net2] guest log $GUEST_LOG"

"$GODOT_BIN" --headless --path "$GAME_DIR" --script res://tests/net_two_process_host.gd \
	-- --port="$PORT" --secret="$SECRET" --nonce="$NONCE" --hold="$HOLD_SEC" \
	>"$HOST_LOG" 2>&1 &
HOST_PID=$!
wait_ready "$HOST_LOG" || refuse "the host never printed HOST READY within 25 s"

"$GODOT_BIN" --headless --path "$GAME_DIR" --script res://tests/net_two_process_guest.gd \
	-- --port="$PORT" --secret="$SECRET" \
	>"$GUEST_LOG" 2>&1 &
GUEST_PID=$!

GUEST_CODE=0
wait "$GUEST_PID" || GUEST_CODE=$?
GUEST_PID=""
if [ "$GUEST_CODE" -ne 0 ]; then
	refuse "the guest exited $GUEST_CODE"
fi

HOST_CODE=0
wait "$HOST_PID" || HOST_CODE=$?
HOST_PID=""
if [ "$HOST_CODE" -ne 0 ]; then
	refuse "the host exited $HOST_CODE"
fi

python3 - "$HOST_LOG" "$GUEST_LOG" "$NONCE" <<'PY'
import re
import sys

host_log, guest_log, nonce = sys.argv[1], sys.argv[2], sys.argv[3]
FAIL = []


def read(path):
    with open(path, "r", encoding="utf-8", errors="replace") as handle:
        return handle.read()


def result_line(text, tag):
    for line in text.splitlines():
        if line.startswith(tag + " RESULT "):
            return dict(re.findall(r"(\w+)=([^\s]+)", line))
    return None


host = result_line(read(host_log), "HOST")
guest = result_line(read(guest_log), "GUEST")
if host is None:
    print("REFUSED: the host log holds no HOST RESULT line")
    sys.exit(1)
if guest is None:
    print("REFUSED: the guest log holds no GUEST RESULT line")
    sys.exit(1)


def num(row, key):
    try:
        return float(row[key])
    except (KeyError, ValueError):
        print("REFUSED: the result row has no numeric '%s'" % key)
        sys.exit(1)


def check(ok, label, detail=""):
    print(("PASS: " if ok else "FAIL: ") + label + (" " + detail if detail else ""))
    if not ok:
        FAIL.append(label)


# 1. Two processes, not one.
check(host["pid"] != guest["pid"],
      "the host and the guest are distinct PIDs",
      "(host %s, guest %s)" % (host["pid"], guest["pid"]))
check(int(num(host, "peak_peers")) == 1,
      "the host accepted one peer over the wire",
      "(peak %s)" % host["peak_peers"])
# 2. The value this runner invented reached the guest through the host.
check(guest.get("wire_nonce") == nonce,
      "the guest read the runner's nonce off the wire",
      "(sent %s, read %s)" % (nonce, guest.get("wire_nonce")))
# 3. The guest's copy of the host's state is the host's own number.
check(abs(num(guest, "wire_end_x") - num(host, "to_x")) <= 0.001
      and abs(num(guest, "wire_end_z") - num(host, "to_z")) <= 0.001,
      "the guest's end state equals the host's declared end",
      "(host %.3f/%.3f, guest %.3f/%.3f)"
      % (num(host, "to_x"), num(host, "to_z"), num(guest, "wire_end_x"), num(guest, "wire_end_z")))
# 4. The presented body stands where the wire says, and it travelled the move.
tolerance = num(guest, "tolerance")
check(num(guest, "err") <= tolerance,
      "the proxy body stands within %.2f m of the state" % tolerance,
      "(%.3f m)" % num(guest, "err"))
check(num(guest, "moved") >= 2.8,
      "the proxy body travelled the 3 m the host walked",
      "(%.3f m)" % num(guest, "moved"))
check(int(num(host, "moved")) == 1,
      "the host walked its body after the guest joined",
      "(ticks %s, snapshots %s)" % (host["ticks"], guest["snapshots"]))

print("[net2] host pid=%s port=%s ticks=%s | guest pid=%s rtt=%sms snapshots=%s"
      % (host["pid"], host["port"], host["ticks"], guest["pid"], guest["rtt"],
         guest["snapshots"]))
if FAIL:
    print("REFUSED: %d check(s) failed: %s" % (len(FAIL), ", ".join(FAIL)))
    sys.exit(1)
PY

# --- the negative control: the same wire must REFUSE a wrong secret ----------
echo "[net2] negative control: a guest with the wrong secret"
CTRL_PORT=$(free_port) || refuse "no free UDP port for the negative control"
"$GODOT_BIN" --headless --path "$GAME_DIR" --script res://tests/net_two_process_host.gd \
	-- --port="$CTRL_PORT" --secret="$SECRET" --nonce="$NONCE" --hold="$HOLD_SEC" \
	>"$CTRL_HOST_LOG" 2>&1 &
HOST_PID=$!
wait_ready "$CTRL_HOST_LOG" || refuse "the control host never printed HOST READY within 25 s"

"$GODOT_BIN" --headless --path "$GAME_DIR" --script res://tests/net_two_process_guest.gd \
	-- --port="$CTRL_PORT" --secret="not-the-secret" \
	>"$CTRL_GUEST_LOG" 2>&1 &
GUEST_PID=$!
GUEST_CODE=0
wait "$GUEST_PID" || GUEST_CODE=$?
GUEST_PID=""
kill "$HOST_PID" 2>/dev/null || true
wait "$HOST_PID" 2>/dev/null || true
HOST_PID=""

if [ "$GUEST_CODE" -eq 0 ]; then
	refuse "the wrong-secret guest exited 0; the control cannot prove a refusal"
fi
if ! grep -q '^GUEST REFUSED: net refused: wrong secret' "$CTRL_GUEST_LOG"; then
	refuse "the wrong-secret guest did not name 'wrong secret'"
fi
echo "PASS: a wrong secret is refused by name across processes ($(grep -m1 '^GUEST REFUSED' "$CTRL_GUEST_LOG"))"

echo "NET TWO PROCESS: PASS"
