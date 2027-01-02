#!/bin/sh
# shard_seam_harness.sh -- the TWO-PROCESS seam read receipt (T0G33P-SYN-8ZKNJ).
#
# What is REAL here: two shard PROCESSES, one coordinator process, the Python
# TCP mesh broker, the TCP bus, the coordinator's tick (with its own read stage
# and its own cap), each shard's own T3 tree, and the rows that travel between
# them. The only thing that is MODELLED is the client: it is a position and an
# AOI box on the seat's side of the seam (see game/tests/support/seam_shard.gd),
# because the law under test is the READ, not the ENet transport -- the ENet
# path is already receipted by scripts/mesh_scale_harness.sh.
#
# LEG 1 (read budget on):  shard_1's client straddles the seam; shard_2 serves
#                          the foreign band; the seat holds rows that exist ONLY
#                          in shard_2's tree, and the coordinator counts them.
# LEG control (`--per-client`): the OLD protocol on the SAME clients -- one
#                          request per client. It must LOSE bands (they share
#                          one requester's baseline root), which is what the box
#                          list fixes; a control that served everyone would be
#                          a receipt for nothing.
#
# LEG 2 (COORD_ROUTE_READ_MAX_US=0, the FAILS-FIRST door):
#                          the coordinator refuses every request by name, the
#                          seat holds ZERO foreign rows, and the refusal is
#                          COUNTED on both sides. A leg 2 that "passes" with
#                          foreign rows present is a receipt for nothing.
#
# Usage:  sh scripts/shard_seam_harness.sh            # both legs, verdict
#         sh scripts/shard_seam_harness.sh --leg=on   # one leg
#         sh scripts/shard_seam_harness.sh --clients=32  # a boundary crowd
#
# Env: GODOT_BIN (default godot), SEAT_HOLD (8), OWNER_HOLD (14),
#      COORD_HOLD (30), CLIENTS (8), MESH_BROKER_PORT (allocated), KEEP_LOGS=1
set -u

ROOT_DIR=$(cd "$(dirname "$0")/.." && pwd)
GAME_DIR="$ROOT_DIR/game"
GODOT_BIN=${GODOT_BIN:-godot}
SEAT_HOLD=${SEAT_HOLD:-8}
OWNER_HOLD=${OWNER_HOLD:-14}
COORD_HOLD=${COORD_HOLD:-30}
CLIENTS=${CLIENTS:-8}
LEGS="on off control"
for arg in "$@"; do
    case "$arg" in
        --leg=on) LEGS="on" ;;
        --leg=off) LEGS="off" ;;
        --leg=control) LEGS="control" ;;
        --clients=*) CLIENTS=${arg#--clients=} ;;
        *) echo "shard_seam_harness: unknown arg '$arg'" >&2; exit 2 ;;
    esac
done
case "$CLIENTS" in ''|*[!0-9]*) echo "shard_seam_harness: --clients needs a number" >&2; exit 2 ;; esac

if [ ! -d "$GAME_DIR/.godot" ]; then
    echo "shard_seam_harness: no import cache at $GAME_DIR/.godot (run --import once)" >&2
    exit 2
fi

STAMP=$(date +%s)
LOG_DIR=${LOG_DIR:-/tmp/shard_seam.$STAMP}
mkdir -p "$LOG_DIR"
echo "[seam] logs: $LOG_DIR"

refuse() { echo "SEAM HARNESS REFUSED: $*" >&2; exit 2; }

# --- ports ---------------------------------------------------------------
# A FRESH port per LEG. Both legs run their own broker, and a broker's listening
# socket outlives its process for a moment, so a port allocated once and reused
# makes leg 2 die on EADDRINUSE ("broker never became ready") -- a harness
# failure that reads like a red receipt. MESH_BROKER_PORT overrides both legs.
alloc_broker_port() {
    PORTS=$(python3 - <<'PY'
import socket
socks = []
ports = []
for _ in range(4):
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    ports.append(s.getsockname()[1])
    socks.append(s)
for s in socks:
    s.close()
print(" ".join(str(p) for p in ports))
PY
    ) || refuse "could not allocate loopback ports"
    BROKER_PORT=$(echo "$PORTS" | cut -d' ' -f1)
    case "$BROKER_PORT" in ''|*[!0-9]*) refuse "bad broker port '$BROKER_PORT'" ;; esac
}
BROKER_PORT_ENV=${MESH_BROKER_PORT:-}
case "$BROKER_PORT_ENV" in ''|*[!0-9]*) BROKER_PORT_ENV="" ;; esac

wait_line() {
    file=$1; pid=$2; pattern=$3; tries=$4
    i=0
    while [ "$i" -lt "$tries" ]; do
        if [ -f "$file" ] && grep -q "$pattern" "$file" 2>/dev/null; then
            return 0
        fi
        if ! kill -0 "$pid" 2>/dev/null; then
            return 1
        fi
        sleep 0.2
        i=$((i + 1))
    done
    return 1
}

cleanup() {
    for pid in ${SEAT_PID:-} ${OWNER_PID:-} ${COORD_PID:-} ${BROKER_PID:-}; do
        kill "$pid" 2>/dev/null
    done
}
trap cleanup EXIT INT TERM

run_leg() {
    leg=$1
    PER_CLIENT=0
    case "$leg" in
        on) CAP=6000 ;;
        off) CAP=0 ;;
        control) CAP=6000; PER_CLIENT=1 ;;
    esac
    if [ -n "$BROKER_PORT_ENV" ]; then BROKER_PORT=$BROKER_PORT_ENV; else alloc_broker_port; fi
    echo "[seam] === LEG $leg (COORD_ROUTE_READ_MAX_US=$CAP) ==="
    SEAT_OUT="$LOG_DIR/seat.$leg.json"
    OWNER_OUT="$LOG_DIR/owner.$leg.json"
    BROKER_LOG="$LOG_DIR/broker.$leg.log"
    COORD_LOG="$LOG_DIR/coord.$leg.log"
    SEAT_LOG="$LOG_DIR/seat.$leg.log"
    OWNER_LOG="$LOG_DIR/owner.$leg.log"

    MESH_BROKER_HOST=127.0.0.1 MESH_BROKER_PORT="$BROKER_PORT" \
        python3 "$ROOT_DIR/srv/mesh-broker/main.py" >"$BROKER_LOG" 2>&1 &
    BROKER_PID=$!
    wait_line "$BROKER_LOG" "$BROKER_PID" '^MESH BROKER READY' 100 || refuse "broker never became ready"

    START_MODE=coordinator SHARD_BUS_BACKEND=tcp MESH_BROKER_HOST=127.0.0.1 MESH_BROKER_PORT="$BROKER_PORT" \
        COORD_ROUTE_READ_MAX_US="$CAP" \
        "$GODOT_BIN" --headless --path "$GAME_DIR" --script res://tests/support/mesh_coordinator.gd \
        -- --shards=2 --hold="$COORD_HOLD" --tick_ms=50 --mem_every_ms=5000 \
        >"$COORD_LOG" 2>&1 &
    COORD_PID=$!
    wait_line "$COORD_LOG" "$COORD_PID" '^COORDINATOR READY ' 400 || refuse "coordinator never became ready"

    SHARD_ID=shard_2 SHARD_BUS_BACKEND=tcp MESH_BROKER_HOST=127.0.0.1 MESH_BROKER_PORT="$BROKER_PORT" \
        "$GODOT_BIN" --headless --path "$GAME_DIR" --script res://tests/support/seam_shard.gd \
        -- --shard=shard_2 --partner=shard_1 --role=owner --hold="$OWNER_HOLD" --rows=4 --out="$OWNER_OUT" \
        >"$OWNER_LOG" 2>&1 &
    OWNER_PID=$!
    wait_line "$OWNER_LOG" "$OWNER_PID" '^SEAM SHARD READY' 400 || refuse "owner shard never became ready"

    SHARD_ID=shard_1 SHARD_BUS_BACKEND=tcp MESH_BROKER_HOST=127.0.0.1 MESH_BROKER_PORT="$BROKER_PORT" \
        "$GODOT_BIN" --headless --path "$GAME_DIR" --script res://tests/support/seam_shard.gd \
        -- --shard=shard_1 --partner=shard_2 --role=seat --hold="$SEAT_HOLD" --rows=4 \
        --clients="$CLIENTS" --per-client="$PER_CLIENT" --out="$SEAT_OUT" \
        >"$SEAT_LOG" 2>&1 &
    SEAT_PID=$!
    wait_line "$SEAT_LOG" "$SEAT_PID" '^SEAM SHARD READY' 400 || refuse "seat shard never became ready"

    # Wait for both shard processes to finish (their receipts are written at exit).
    wait "$SEAT_PID" 2>/dev/null
    wait "$OWNER_PID" 2>/dev/null
    # The coordinator prints its RESULT when its own hold expires.
    i=0
    while [ "$i" -lt 400 ]; do
        if grep -q '^COORDINATOR RESULT' "$COORD_LOG" 2>/dev/null; then
            break
        fi
        if ! kill -0 "$COORD_PID" 2>/dev/null; then
            break
        fi
        sleep 0.25
        i=$((i + 1))
    done
    kill "$COORD_PID" 2>/dev/null
    kill "$BROKER_PID" 2>/dev/null
    COORD_PID=""
    BROKER_PID=""
    SEAT_PID=""
    OWNER_PID=""

    if [ ! -s "$SEAT_OUT" ] || [ ! -s "$OWNER_OUT" ]; then
        echo "SEAM HARNESS FAIL leg=$leg missing shard receipt(s)"
        return 1
    fi
    python3 "$ROOT_DIR/scripts/seam_verdict.py" --leg="$leg" \
        --seat="$SEAT_OUT" --owner="$OWNER_OUT" --coord="$COORD_LOG"
}

FAILED=0
for leg in $LEGS; do
    run_leg "$leg" || FAILED=1
done

if [ "$FAILED" -eq 0 ]; then
    echo "[seam] PASS"
    if [ "${KEEP_LOGS:-0}" = "1" ]; then
        echo "[seam] logs kept: $LOG_DIR"
    fi
    exit 0
fi
echo "[seam] FAIL (logs: $LOG_DIR)" >&2
exit 1
