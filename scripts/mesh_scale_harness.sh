#!/bin/sh
# mesh_scale_harness.sh -- the shard fan-out / coordinator routing harness for
# scale rounds 4-6 (T144-SYN-EMGD9, T147-SYN-FJ4ZX).
#
# Full target topology: 50 shard processes x 100 seats = 5000 real clients,
# with one coordinator process routing cross-shard traffic. This runner has
# only 2 cores and about 4 GiB RAM, so the harness takes SHARDS and
# CLIENTS_PER_SHARD and can be run at smaller rungs honestly:
#   SHARDS=2 CLIENTS_PER_SHARD=100 sh scripts/mesh_scale_harness.sh
#   SHARDS=2 CLIENTS_PER_SHARD=250 EVENTS_PER_SEC=250 sh scripts/mesh_scale_harness.sh
#   SHARDS=1 CLIENTS_PER_SHARD=300 EVENTS_PER_SEC=300 sh scripts/mesh_scale_harness.sh
#   SHARDS=50 CLIENTS_PER_SHARD=100 sh scripts/mesh_scale_harness.sh   # full target (big host)
#
# Real pieces (no mock shards):
#   - one Python stdlib TCP mesh broker (srv/mesh-broker/main.py);
#   - one Godot coordinator process running the real CoordinatorService bound
#     to the TCP bus (SHARD_BUS_BACKEND=tcp) and ticking coordinator_tick()
#     at 20 Hz;
#   - SHARDS Godot shard processes, each running the real NetworkManager ENet
#     server and the real scoped AOI/delta 20 Hz broadcast for its real ENet
#     clients, with SHARD_ID=shard_N. The harness passes --seat_cap=CLIENTS_PER_SHARD
#     so the shard process overrides NetworkManager.MAX_PLAYERS for that test
#     process only (production default stays GameConfig 100; harness bound 512);
#   - one guest process per shard holding CLIENTS_PER_SHARD real ENet peers
#     (nm_scale_client.gd, --churn=$CHURN; with CHURN=1 the guests really
#     leave and rejoin for the whole run and each shard emits route requests
#     while it has live peers).
#
# SHARDS=1 is a SELF-ROUTED rung, not cross-shard traffic: the single shard
# targets itself, the coordinator still resolves and routes every request
# (real roster and explicit target shard), and the harness labels the run
# self_routed=1 and checks routed_same_source instead of routed_foreign.
# SHARDS>=2 keeps the strict cross-shard foreign-source check unchanged.
#
# Non-loopback addresses (T145-SYN-4BFK9): MESH_BROKER_HOST is the dial
# address given to the coordinator and shards (default 127.0.0.1),
# MESH_BROKER_BIND is the broker listen address (default MESH_BROKER_HOST),
# GUEST_HOST (optional) is passed to nm_scale_client.gd as --host=<addr> so
# real ENet guests can connect to a shard on a non-loopback address.
# GUEST_PROJECT (default $GAME_DIR) and GUEST_SCRIPT (default the absolute
# path $GAME_DIR/tests/support/nm_scale_client.gd) select the Godot project
# and script for the guest processes. A minimal guest project with no game
# autoloads can be passed as GUEST_PROJECT with the absolute GUEST_SCRIPT path
# (the script must be a filesystem path, not res://, when the guest project
# is not $GAME_DIR).
#
# Stalled-host test (T151-SYN-16B6T): STALL_MS>0 freezes the coordinator PID
# and the STALL_SHARD_INDEX shard PID together with SIGSTOP for STALL_MS at
# STALL_AT_S seconds after the load guest starts, then resumes them with
# SIGCONT. The coordinator and shard logs record stall_seen/stall_gap_max_us,
# all post-stall ticks and the first 20 recovery ticks separately; the
# harness gates no dropped events, 0 guest join failures, the stall gap, and
# the recovery window (immediate backlog drain / catch-up burst).
#
# Scheduling isolation (T146-SYN-EZ9TX): the coordinator process runs at the
# default priority while the broker and shard processes are launched with
# `nice -n $OTHER_NICE` (default 10). On a 2-core runner the shard/guest
# processes otherwise preempt the control-plane coordinator tick for 50-66 ms;
# the budget, tick rate, event rate and workload are unchanged. Scale round 7
# (T148-SYN-12RGA) also runs the load guest at `nice -n $GUEST_NICE` (default
# 19) and staggers each shard's 20 Hz tick phase by (i-1)*50ms/SHARDS so 6+
# shard processes on 2 cores do not all wake in the same instant.
#
# Cross-shard routing is real and cross-process: a shard publishes a route
# request to the broker topic coordinator:route -> the coordinator tick
# drains it, resolves the destination (roster target_player or explicit
# target_shard) and publishes to coordinator:shard:<target> -> the target
# shard process receives it on its own TCP connection and counts it (foreign
# source check). EVENTS_PER_SEC is events per second PER SHARD (default 100 =
# one event per seat per second once a shard is full; at 50 shards that is the
# 5000 events/s target rate).
#
# The runner asserts:
#   - every shard advertises the requested CLIENTS_PER_SHARD seat cap and
#     seated its CLIENTS_PER_SHARD real clients (sum peak peers == total
#     clients, client join failures 0);
#   - the coordinator registry saw all SHARDS shards and roster_peak reached
#     the total client count;
#   - routing is lossless: coordinator routed_total + dropped == emitted,
#     dropped == 0, sum shard routed_received == routed_total, both
#     roster-resolved and explicit-target routes exercised; for SHARDS>=2
#     every received event came from another shard process, for SHARDS=1
#     every received event returned from the same shard (self-routed);
#   - the coordinator tick budget holds: tick p50 <= budget, tick p99 <=
#     budget and 0 ticks over 50 ms (COORDINATOR_TICK_BUDGET_US);
#   - the engine log stays clean: 0 `Invalid target peer` lines (a refused or
#     removed peer left in SceneMultiplayer) and 0 `Unable to send packet`
#     lines (a state RPC sent to a peer already in ENet disconnect handshake)
#     across the coordinator, broker, shard and guest logs. The refused-peer
#     lifecycle (SceneMultiplayer.disconnect_peer) and the skip-disconnecting
#     guard in broadcast_world_state_scoped keep both at 0; the harness counts
#     them and fails if they return.
# The summary prints measured real clients beside the 5000 full target; it
# never reports a topology that was not actually spawned.
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
GAME_DIR="$ROOT_DIR/game"
GODOT_BIN=${GODOT_BIN:-godot}
SHARDS=${SHARDS:-2}
CLIENTS_PER_SHARD=${CLIENTS_PER_SHARD:-100}
HARNESS_MAX_SEATS=${HARNESS_MAX_SEATS:-512}
SECONDS_RUN=${SECONDS:-20}
EVENTS_PER_SEC=${EVENTS_PER_SEC:-100}
AOI_RADIUS=${AOI_RADIUS:-25}
DELTA=${DELTA:-1}
CHURN=${CHURN:-0}
## Nice level for the broker and shards (coordinator stays at 0). The load
## guests default to the lowest priority (19): under 6x100 churn on 2 cores
## a nice-10 guest let shard ticks stall 60-80 ms in scheduling preemption
## (T148-SYN-12RGA soak diagnosis); shards keep OTHER_NICE so they win CPU
## over the load generator.
OTHER_NICE=${OTHER_NICE:-10}
GUEST_NICE=${GUEST_NICE:-19}
## Idle poll delay between frames in each shard process. 4 ms cuts the
## 108-autoload per-frame CPU that caused 50-80 ms scheduling stalls on 2
## cores while still polling ENet at ~250 Hz (T148-SYN-12RGA).
SHARD_LOOP_DELAY_MS=${SHARD_LOOP_DELAY_MS:-4}
## Per-tick wall budget for scoped broadcast peer slicing (T148-SYN-12RGA).
## 0 disables slicing; 1..999 clamps to 1000 us in mesh_shard.gd.
TICK_SLICE_US=${TICK_SLICE_US:-6000}
## T151-SYN-16B6T: external-freeze test. 0 disables. With STALL_MS>0 the
## harness freezes the coordinator and STALL_SHARD_INDEX for STALL_MS ms, at
## STALL_AT_S seconds after the load guest starts, with SIGSTOP/SIGCONT on
## explicit PIDs; processes record post-stall ticks for the recovery gate.
STALL_MS=${STALL_MS:-0}
STALL_AT_S=${STALL_AT_S:-5}
STALL_SHARD_INDEX=${STALL_SHARD_INDEX:-2}
STALL_GAP_US=${STALL_GAP_US:-150000}
MESH_BROKER_HOST=${MESH_BROKER_HOST:-127.0.0.1}
MESH_BROKER_BIND=${MESH_BROKER_BIND:-$MESH_BROKER_HOST}
GUEST_HOST=${GUEST_HOST:-}
## Scale round 6 (T147-SYN-FJ4ZX): guests run in the minimal
## game/tests/support/scale_guest project (no game autoloads) and ONE guest
## process holds the peers for every shard (--targets=PORT:COUNT,...). Set
## GUEST_PROJECT=$GAME_DIR COMBINED_GUEST=0 to get the old one-full-project-
## guest-per-shard behavior.
GUEST_PROJECT=${GUEST_PROJECT:-$GAME_DIR/tests/support/scale_guest}
GUEST_SCRIPT=${GUEST_SCRIPT:-$GAME_DIR/tests/support/nm_scale_client.gd}
COMBINED_GUEST=${COMBINED_GUEST:-1}
## Scale round 8 (T151-SYN-16B6T): shards and the coordinator run in the
## minimal game/tests/support/scale_shard project (real NetworkManager,
## CoordinatorService, TcpShardBus, GameConfig, GameLog; six inert autoload
## stubs) instead of booting all 108 full-game autoloads per process. That
## cuts the fixed per-process RSS from ~253 MB to about the headless engine
## floor. Set SHARD_PROJECT=$GAME_DIR COORD_PROJECT=$GAME_DIR (and the script
## paths) to run the old full-project behavior.
SHARD_PROJECT=${SHARD_PROJECT:-$GAME_DIR/tests/support/scale_shard}
COORD_PROJECT=${COORD_PROJECT:-$SHARD_PROJECT}
SHARD_SCRIPT=${SHARD_SCRIPT:-$GAME_DIR/tests/support/mesh_shard.gd}
COORD_SCRIPT=${COORD_SCRIPT:-$GAME_DIR/tests/support/mesh_coordinator.gd}
MEM_EVERY_MS=${MEM_EVERY_MS:-5000}
MEM_EVERY_MS=${MEM_EVERY_MS:-5000}
KEEP_LOGS=${KEEP_LOGS:-0}
STAMP=$$
LOG_DIR=${TMPDIR:-/tmp}
BROKER_LOG="$LOG_DIR/mesh_broker.$STAMP.log"
COORD_LOG="$LOG_DIR/mesh_coordinator.$STAMP.log"
STOP_FILE="$LOG_DIR/mesh_stop.$STAMP"
BROKER_PID=""
COORD_PID=""
SHARD_PIDS=""
CLIENT_PIDS=""
FREEZER_PID=""
STALL_TARGET_PID=""

cleanup() {
	# If a stall freeze is active, resume stopped targets (SIGTERM does not
	# run on a SIGSTOPped process) and stop the freezer by explicit PID.
	if [ -n "$STALL_TARGET_PID" ] && [ -n "$COORD_PID" ]; then
		kill -CONT "$COORD_PID" "$STALL_TARGET_PID" 2>/dev/null || true
	fi
	# Kill by explicit PID only, never by pattern.
	for pid in $FREEZER_PID $CLIENT_PIDS $SHARD_PIDS "$COORD_PID" "$BROKER_PID"; do
		if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
			kill "$pid" 2>/dev/null || true
		fi
	done
	rm -f "$STOP_FILE"
	if [ "${KEEP_LOGS:-0}" != "1" ]; then
		rm -f "$BROKER_LOG" "$COORD_LOG" \
			"$LOG_DIR"/mesh_shard."$STAMP".*.log \
			"$LOG_DIR"/mesh_client."$STAMP".*.log
	fi
}
trap cleanup EXIT

refuse() {
	echo "REFUSED: $1"
	for f in "$BROKER_LOG" "$COORD_LOG"; do
		if [ -f "$f" ]; then
			echo "--- $(basename "$f") ---"
			tail -n 15 "$f"
		fi
	done
	exit 1
}

CAP=$(python3 - "$ROOT_DIR/game/core/autoload/network_manager.gd" <<'PY'
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
m = re.search(r"^var MAX_PLAYERS:\s*int\s*=\s*(\d+)", text, re.M)
if not m:
    raise SystemExit("cannot read NetworkManager.MAX_PLAYERS from %s" % sys.argv[1])
print(m.group(1))
PY
) || refuse "cannot read the transport cap from network_manager.gd"

case "$SHARDS" in ''|*[!0-9]*) refuse "SHARDS must be a positive integer (got '$SHARDS')" ;; esac
case "$CLIENTS_PER_SHARD" in ''|*[!0-9]*) refuse "CLIENTS_PER_SHARD must be a positive integer (got '$CLIENTS_PER_SHARD')" ;; esac
case "$EVENTS_PER_SEC" in ''|*[!0-9]*) refuse "EVENTS_PER_SEC must be a positive integer (got '$EVENTS_PER_SEC')" ;; esac
case "$SECONDS_RUN" in ''|*[!0-9]*) refuse "SECONDS must be a positive integer (got '$SECONDS_RUN')" ;; esac
case "$HARNESS_MAX_SEATS" in ''|*[!0-9]*) refuse "HARNESS_MAX_SEATS must be a positive integer (got '$HARNESS_MAX_SEATS')" ;; esac
if [ "$HARNESS_MAX_SEATS" -lt 1 ] || [ "$HARNESS_MAX_SEATS" -gt 512 ]; then
	refuse "HARNESS_MAX_SEATS=$HARNESS_MAX_SEATS is outside 1..512"
fi
case "$OTHER_NICE" in ''|*[!0-9]*) refuse "OTHER_NICE must be an integer 0..19 (got '$OTHER_NICE')" ;; esac
if [ "$OTHER_NICE" -gt 19 ]; then
	refuse "OTHER_NICE=$OTHER_NICE is outside 0..19 (nice range)"
fi
case "$GUEST_NICE" in ''|*[!0-9]*) refuse "GUEST_NICE must be an integer 0..19 (got '$GUEST_NICE')" ;; esac
if [ "$GUEST_NICE" -gt 19 ]; then
	refuse "GUEST_NICE=$GUEST_NICE is outside 0..19 (nice range)"
fi
case "$SHARD_LOOP_DELAY_MS" in ''|*[!0-9]*) refuse "SHARD_LOOP_DELAY_MS must be an integer 0..20 (got '$SHARD_LOOP_DELAY_MS')" ;; esac
if [ "$SHARD_LOOP_DELAY_MS" -gt 20 ]; then
	refuse "SHARD_LOOP_DELAY_MS=$SHARD_LOOP_DELAY_MS is outside 0..20 ms"
fi
case "$STALL_MS" in ''|*[!0-9]*) refuse "STALL_MS must be an integer 0..5000 (got '$STALL_MS')" ;; esac
case "$STALL_AT_S" in ''|*[!0-9]*) refuse "STALL_AT_S must be an integer (got '$STALL_AT_S')" ;; esac
case "$STALL_SHARD_INDEX" in ''|*[!0-9]*) refuse "STALL_SHARD_INDEX must be an integer (got '$STALL_SHARD_INDEX')" ;; esac
case "$STALL_GAP_US" in ''|*[!0-9]*) refuse "STALL_GAP_US must be an integer (got '$STALL_GAP_US')" ;; esac
if [ "$STALL_MS" -gt 5000 ]; then
	refuse "STALL_MS=$STALL_MS is outside 0..5000 ms"
fi
STALL_GAP_ACTIVE=0
if [ "$STALL_MS" -gt 0 ]; then
	if [ "$STALL_AT_S" -lt 1 ] || [ "$STALL_AT_S" -ge "$SECONDS_RUN" ]; then
		refuse "STALL_AT_S must be 1..SECONDS-1 for stall mode (got STALL_AT_S=$STALL_AT_S SECONDS=$SECONDS_RUN)"
	fi
	if [ "$STALL_SHARD_INDEX" -lt 1 ] || [ "$STALL_SHARD_INDEX" -gt "$SHARDS" ]; then
		refuse "STALL_SHARD_INDEX=$STALL_SHARD_INDEX is outside 1..$SHARDS"
	fi
	if [ "$STALL_GAP_US" -lt 50000 ]; then
		refuse "STALL_GAP_US=$STALL_GAP_US must be >= 50000"
	fi
	STALL_GAP_ACTIVE=$STALL_GAP_US
fi
case "$CHURN" in 0|1) ;; *) refuse "CHURN must be 0 or 1 (got '$CHURN')" ;; esac
case "$COMBINED_GUEST" in 0|1) ;; *) refuse "COMBINED_GUEST must be 0 or 1 (got '$COMBINED_GUEST')" ;; esac
if [ -z "$MESH_BROKER_HOST" ] || [ -z "$MESH_BROKER_BIND" ]; then
	refuse "MESH_BROKER_HOST and MESH_BROKER_BIND must be non-empty"
fi
if [ "$SHARDS" -lt 1 ]; then
	refuse "SHARDS=$SHARDS must be >= 1"
fi
if [ "$CLIENTS_PER_SHARD" -lt 1 ] || [ "$CLIENTS_PER_SHARD" -gt "$HARNESS_MAX_SEATS" ]; then
	refuse "CLIENTS_PER_SHARD=$CLIENTS_PER_SHARD is outside 1..$HARNESS_MAX_SEATS (harness seat cap; NetworkManager base default $CAP)"
fi
if [ ! -d "$GUEST_PROJECT" ]; then
	refuse "GUEST_PROJECT=$GUEST_PROJECT is not a directory"
fi
if [ ! -f "$GUEST_SCRIPT" ]; then
	refuse "GUEST_SCRIPT=$GUEST_SCRIPT is not a file (use an absolute path when GUEST_PROJECT is not game/)"
fi
if [ "$EVENTS_PER_SEC" -lt 1 ]; then
	refuse "EVENTS_PER_SEC must be >= 1 (got $EVENTS_PER_SEC)"
fi
if [ "$SECONDS_RUN" -lt 1 ]; then
	refuse "SECONDS must be >= 1 (got $SECONDS_RUN)"
fi
if [ ! -f "$ROOT_DIR/srv/mesh-broker/main.py" ]; then
	refuse "missing srv/mesh-broker/main.py"
fi
if [ ! -f "$SHARD_PROJECT/project.godot" ] || [ ! -f "$COORD_PROJECT/project.godot" ]; then
	refuse "missing project.godot in SHARD_PROJECT=$SHARD_PROJECT or COORD_PROJECT=$COORD_PROJECT"
fi
if [ ! -f "$SHARD_SCRIPT" ] || [ ! -f "$COORD_SCRIPT" ]; then
	refuse "missing mesh harness scripts: SHARD_SCRIPT=$SHARD_SCRIPT COORD_SCRIPT=$COORD_SCRIPT"
fi
if { [ "$SHARD_PROJECT" = "$GAME_DIR" ] || [ "$COORD_PROJECT" = "$GAME_DIR" ]; } && [ ! -d "$GAME_DIR/.godot" ]; then
	refuse "no import cache at $GAME_DIR/.godot; run the test runner or --import once to warm it"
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

# One free TCP port for the broker plus one free UDP port per shard.
PORTS=$(MESH_SHARDS="$SHARDS" MESH_BROKER_BIND="$MESH_BROKER_BIND" python3 - <<'PY'
import os, socket
n = int(os.environ["MESH_SHARDS"])
bind_host = os.environ.get("MESH_BROKER_BIND", "127.0.0.1")
t = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
t.bind((bind_host, 0))
broker_port = t.getsockname()[1]
t.close()
socks = []
ports = []
for _ in range(n):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("127.0.0.1", 0))
    ports.append(s.getsockname()[1])
    socks.append(s)
for s in socks:
    s.close()
print(broker_port, " ".join(str(p) for p in ports))
PY
) || refuse "could not allocate loopback ports"
BROKER_PORT=$(echo "$PORTS" | cut -d' ' -f1)
case "$BROKER_PORT" in ''|*[!0-9]*) refuse "bad broker port from port helper ('$BROKER_PORT')" ;; esac

TOTAL_CLIENTS=$((SHARDS * CLIENTS_PER_SHARD))
GUEST_HOST_ARG=""
if [ -n "$GUEST_HOST" ]; then
	GUEST_HOST_ARG="--host=$GUEST_HOST"
fi
SELF_ROUTED=0
if [ "$SHARDS" -eq 1 ]; then
	SELF_ROUTED=1
fi
echo "[meshscale] config: shards=$SHARDS clients_per_shard=$CLIENTS_PER_SHARD total_real_clients=$TOTAL_CLIENTS full_target_clients=5000 events_per_sec_per_shard=$EVENTS_PER_SEC total_events_per_sec=$((SHARDS * EVENTS_PER_SEC)) seconds=$SECONDS_RUN churn=$CHURN aoi_radius=$AOI_RADIUS delta=$DELTA base_cap=$CAP seat_cap=$CLIENTS_PER_SHARD broker_host=$MESH_BROKER_HOST broker_bind=$MESH_BROKER_BIND broker_port=$BROKER_PORT guest_host=${GUEST_HOST:-127.0.0.1} guest_project=$GUEST_PROJECT guest_script=$GUEST_SCRIPT shard_project=$SHARD_PROJECT shard_script=$SHARD_SCRIPT coord_project=$COORD_PROJECT coord_script=$COORD_SCRIPT combined_guest=$COMBINED_GUEST self_routed=$SELF_ROUTED other_nice=$OTHER_NICE guest_nice=$GUEST_NICE shard_loop_delay_ms=$SHARD_LOOP_DELAY_MS tick_slice_us=$TICK_SLICE_US stall_ms=$STALL_MS stall_at_s=$STALL_AT_S stall_shard_index=$STALL_SHARD_INDEX"

MESH_BROKER_HOST="$MESH_BROKER_HOST" MESH_BROKER_BIND="$MESH_BROKER_BIND" MESH_BROKER_PORT="$BROKER_PORT" \
	nice -n "$OTHER_NICE" python3 "$ROOT_DIR/srv/mesh-broker/main.py" >"$BROKER_LOG" 2>&1 &
BROKER_PID=$!
wait_line "$BROKER_LOG" "$BROKER_PID" '^MESH BROKER READY' 100 || refuse "the mesh broker never became ready"

# Wide meshes boot many full-project shard processes at once; on a 4-core CI
# runner 20 shards take over 40 s to print SHARD READY. Scale both the ready
# wait and the coordinator hold with shard count so wide boot is not a timeout.
READY_WAIT_TRIES=$((400 + SHARDS * 30))
COORD_HOLD=$((SECONDS_RUN + 90 + SHARDS * 5))
START_MODE=coordinator SHARD_BUS_BACKEND=tcp MESH_BROKER_HOST="$MESH_BROKER_HOST" MESH_BROKER_PORT="$BROKER_PORT" \
	"$GODOT_BIN" --headless --path "$COORD_PROJECT" --script "$COORD_SCRIPT" \
	-- --shards="$SHARDS" --hold="$COORD_HOLD" --tick_ms=50 --mem_every_ms="$MEM_EVERY_MS" \
	--stall_gap_us="$STALL_GAP_ACTIVE" \
	>"$COORD_LOG" 2>&1 &
COORD_PID=$!
wait_line "$COORD_LOG" "$COORD_PID" '^COORDINATOR READY ' 400 || refuse "the coordinator never printed COORDINATOR READY"

i=1
while [ "$i" -le "$SHARDS" ]; do
	PORT_I=$(echo "$PORTS" | cut -d' ' -f$((i + 1)))
	NEXT=$((i % SHARDS + 1))
	SLOG="$LOG_DIR/mesh_shard.$STAMP.$i.log"
	TICK_PHASE_US=$(( (i - 1) * 50000 / SHARDS ))
	SHARD_ID="shard_$i" SHARD_NAME="shard_$i" SHARD_BUS_BACKEND=tcp \
		MESH_BROKER_HOST="$MESH_BROKER_HOST" MESH_BROKER_PORT="$BROKER_PORT" \
		nice -n "$OTHER_NICE" "$GODOT_BIN" --headless --path "$SHARD_PROJECT" --script "$SHARD_SCRIPT" \
		-- --shard_id="shard_$i" --port="$PORT_I" --clients="$CLIENTS_PER_SHARD" \
		--seat_cap="$CLIENTS_PER_SHARD" --tick_slice_us="$TICK_SLICE_US" \
		--tick_phase_us="$TICK_PHASE_US" --loop_delay_ms="$SHARD_LOOP_DELAY_MS" \
		--hold="$((SECONDS_RUN + 45))" --events_per_sec="$EVENTS_PER_SEC" \
		--stall_gap_us="$STALL_GAP_ACTIVE" \
		--target_shard="shard_$NEXT" --aoi_radius="$AOI_RADIUS" --delta="$DELTA" \
		--churn="$CHURN" --mem_every_ms="$MEM_EVERY_MS" --settle_ms=1500 \
		--stop_file="$STOP_FILE" \
		>"$SLOG" 2>&1 &
	SHARD_PIDS="$SHARD_PIDS $!"
	i=$((i + 1))
done

i=1
for pid in $SHARD_PIDS; do
	SLOG="$LOG_DIR/mesh_shard.$STAMP.$i.log"
	wait_line "$SLOG" "$pid" '^SHARD READY ' "$READY_WAIT_TRIES" || {
		echo "--- shard_$i log ---"
		tail -n 15 "$SLOG" 2>/dev/null || true
		refuse "shard_$i never printed SHARD READY"
	}
	i=$((i + 1))
done
# Let broker-side mesh registration and target-topic subscriptions settle.
sleep 1

if [ "$COMBINED_GUEST" = "1" ]; then
	TARGETS=""
	i=1
	while [ "$i" -le "$SHARDS" ]; do
		PORT_I=$(echo "$PORTS" | cut -d' ' -f$((i + 1)))
		if [ -n "$TARGETS" ]; then
			TARGETS="$TARGETS,"
		fi
		TARGETS="${TARGETS}${PORT_I}:${CLIENTS_PER_SHARD}"
		i=$((i + 1))
	done
	CLOG="$LOG_DIR/mesh_client.$STAMP.1.log"
	nice -n "$GUEST_NICE" "$GODOT_BIN" --headless --path "$GUEST_PROJECT" --script "$GUEST_SCRIPT" \
		-- --targets="$TARGETS" --index=0 --seconds="$SECONDS_RUN" --churn="$CHURN" --stagger_ms=0 --mem_every_ms="$MEM_EVERY_MS" $GUEST_HOST_ARG \
		>"$CLOG" 2>&1 &
	CLIENT_PIDS="$CLIENT_PIDS $!"
else
	i=1
	while [ "$i" -le "$SHARDS" ]; do
		PORT_I=$(echo "$PORTS" | cut -d' ' -f$((i + 1)))
		CLOG="$LOG_DIR/mesh_client.$STAMP.$i.log"
		nice -n "$GUEST_NICE" "$GODOT_BIN" --headless --path "$GUEST_PROJECT" --script "$GUEST_SCRIPT" \
			-- --port="$PORT_I" --index="$i" --peers="$CLIENTS_PER_SHARD" \
			--seconds="$SECONDS_RUN" --churn="$CHURN" --stagger_ms=0 --mem_every_ms="$MEM_EVERY_MS" $GUEST_HOST_ARG \
			>"$CLOG" 2>&1 &
		CLIENT_PIDS="$CLIENT_PIDS $!"
		i=$((i + 1))
	done
fi

if [ "$STALL_MS" -gt 0 ]; then
	STALL_TARGET_PID=""
	_idx=1
	for _spid in $SHARD_PIDS; do
		if [ "$_idx" -eq "$STALL_SHARD_INDEX" ]; then
			STALL_TARGET_PID=$_spid
		fi
		_idx=$((_idx + 1))
	done
	if [ -z "$STALL_TARGET_PID" ]; then
		refuse "cannot resolve shard $STALL_SHARD_INDEX for the stall freeze"
	fi
	# Python sleeps in-process (no child sleep to orphan) and resumes both
	# targets in a finally block; cleanup kills this PID and SIGCONTs targets.
	python3 - "$STALL_AT_S" "$STALL_MS" "$COORD_PID" "$STALL_TARGET_PID" "$STALL_SHARD_INDEX" <<'PY' &
import os
import signal
import sys
import time

at_s = float(sys.argv[1])
stall_ms = int(sys.argv[2])
coord_pid = int(sys.argv[3])
shard_pid = int(sys.argv[4])
shard_index = int(sys.argv[5])
time.sleep(at_s)
try:
    os.kill(coord_pid, 0)
    os.kill(shard_pid, 0)
except OSError:
    print("[meshscale] stall: skip freeze (a target exited before at_s=%g)" % at_s, flush=True)
    sys.exit(0)
print("[meshscale] stall: freeze start ms=%d coordinator_pid=%d shard_index=%d shard_pid=%d at_s=%g" % (
    stall_ms, coord_pid, shard_index, shard_pid, at_s), flush=True)
try:
    os.kill(coord_pid, signal.SIGSTOP)
    os.kill(shard_pid, signal.SIGSTOP)
    time.sleep(stall_ms / 1000.0)
finally:
    for pid in (coord_pid, shard_pid):
        try:
            os.kill(pid, signal.SIGCONT)
        except OSError:
            pass
print("[meshscale] stall: freeze end ms=%d coordinator_pid=%d shard_index=%d shard_pid=%d" % (
    stall_ms, coord_pid, shard_index, shard_pid), flush=True)
PY
	FREEZER_PID=$!
fi

for pid in $CLIENT_PIDS; do
	code=0
	wait "$pid" || code=$?
	if [ "$code" -ne 0 ]; then
		refuse "a client process exited $code"
	fi
done
CLIENT_PIDS=""
if [ -n "$FREEZER_PID" ]; then
	wait "$FREEZER_PID" || true
	FREEZER_PID=""
fi
# All real clients are done. Wait (bounded) until every shard reports it has
# no live peers left (under heavy churn the server needs a moment to process
# the final disconnects), then let the coordinator and shards drain the last
# routed events and release all shards together so no shard unregisters while
# a peer shard still has traffic in flight.
DRAIN_TRIES=0
while [ "$DRAIN_TRIES" -lt 200 ]; do
	ALL_IDLE=1
	i=1
	while [ "$i" -le "$SHARDS" ]; do
		if ! grep -q '^SHARD IDLE ' "$LOG_DIR/mesh_shard.$STAMP.$i.log" 2>/dev/null; then
			ALL_IDLE=0
		fi
		i=$((i + 1))
	done
	if [ "$ALL_IDLE" = "1" ]; then
		break
	fi
	DRAIN_TRIES=$((DRAIN_TRIES + 1))
	sleep 0.1
done
echo "[meshscale] drain: waited $((DRAIN_TRIES * 100)) ms for every shard to report SHARD IDLE"
sleep 1
: > "$STOP_FILE"

for pid in $SHARD_PIDS; do
	code=0
	wait "$pid" || code=$?
	if [ "$code" -ne 0 ]; then
		refuse "a shard process exited $code"
	fi
done
SHARD_PIDS=""

COORD_CODE=0
wait "$COORD_PID" || COORD_CODE=$?
COORD_PID=""
if [ "$COORD_CODE" -ne 0 ]; then
	refuse "the coordinator exited $COORD_CODE"
fi
# Stop the broker gracefully so it prints its final MESH BROKER STATS line
# (published/delivered/subscriptions/topics/clients/cpu_ms/rss_kb) for the
# summary. Cleanup only kills PIDs that are still alive.
if [ -n "$BROKER_PID" ] && kill -0 "$BROKER_PID" 2>/dev/null; then
	kill -TERM "$BROKER_PID" 2>/dev/null || true
	wait "$BROKER_PID" || true
fi
BROKER_PID=""

python3 - "$COORD_LOG" "$BROKER_LOG" "$LOG_DIR" "$STAMP" "$SHARDS" "$CLIENTS_PER_SHARD" "$CAP" "$SECONDS_RUN" "$EVENTS_PER_SEC" "$CHURN" "$AOI_RADIUS" "$DELTA" "$BROKER_PORT" "$MESH_BROKER_HOST" "$MESH_BROKER_BIND" "${GUEST_HOST:-127.0.0.1}" "$OTHER_NICE" "$GUEST_PROJECT" "$GUEST_SCRIPT" "$COMBINED_GUEST" "$TICK_SLICE_US" "$STALL_MS" "$STALL_AT_S" "$STALL_SHARD_INDEX" "$STALL_GAP_US" <<'PY'
import os
import re
import sys

(coord_log, broker_log, log_dir, stamp, shards, cps, base_cap, seconds,
 events_per_sec, churn, aoi_radius, delta, broker_port, broker_host,
 broker_bind, guest_host, other_nice, guest_project, guest_script,
 combined_guest_text, tick_slice_us, stall_ms_text, stall_at_s_text,
 stall_shard_index_text, stall_gap_us_text) = sys.argv[1:]
combined_guest = combined_guest_text == "1"
stall_ms = int(stall_ms_text)
stall_at_s = int(stall_at_s_text)
stall_shard_index = int(stall_shard_index_text)
stall_gap_us = int(stall_gap_us_text)
stall_on = stall_ms > 0
shards = int(shards)
cps = int(cps)
base_cap = int(base_cap)
seconds = float(seconds)
events_per_sec = int(events_per_sec)
self_routed = (shards == 1)
total_clients = shards * cps
total_events_target = int(shards * events_per_sec * seconds)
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


def fail_refused(msg, paths):
    print("REFUSED: " + msg)
    for path in paths:
        if os.path.exists(path):
            print("--- %s ---" % os.path.basename(path))
            print(read(path)[-1500:])
    sys.exit(1)


coord_text = read(coord_log)
coord_line = first_line(coord_text, "COORDINATOR RESULT ")
broker_text = read(broker_log)
if coord_line is None:
    fail_refused("the coordinator log holds no COORDINATOR RESULT line",
                 [coord_log, broker_log])
coord = kv(coord_line)

shard_rows = []
for i in range(1, shards + 1):
    path = os.path.join(log_dir, "mesh_shard.%s.%d.log" % (stamp, i))
    text = read(path)
    line = first_line(text, "SHARD RESULT ")
    if line is None:
        fail_refused("shard log %s holds no SHARD RESULT line" % path,
                     [path, coord_log])
    shard_rows.append(kv(line))

client_rows = []
guest_processes = 1 if combined_guest else shards
for i in range(1, guest_processes + 1):
    path = os.path.join(log_dir, "mesh_client.%s.%d.log" % (stamp, i))
    text = read(path)
    line = first_line(text, "CLIENT RESULT ")
    if line is None:
        fail_refused("client log %s holds no CLIENT RESULT line" % path,
                     [path, coord_log])
    client_rows.append(kv(line))

# --- engine log noise ------------------------------------------------------
# Count the two misleading engine signatures wherever they appear (raw line
# counts; the Godot error line itself plus any backtrace is left in the log).
noise_needles = {
    "invalid_target_peer": "Invalid target peer",
    "unable_to_send_packet": "Unable to send packet",
}
noise_counts = {key: 0 for key in noise_needles}
noise_texts = [coord_text, broker_text]
for i in range(1, shards + 1):
    noise_texts.append(read(os.path.join(log_dir, "mesh_shard.%s.%d.log" % (stamp, i))))
for i in range(1, guest_processes + 1):
    noise_texts.append(read(os.path.join(log_dir, "mesh_client.%s.%d.log" % (stamp, i))))
for text in noise_texts:
    for key, needle in noise_needles.items():
        noise_counts[key] += text.count(needle)
noise_total = sum(noise_counts.values())

# --- results, bus, cap -----------------------------------------------------
check(True, "one coordinator result, %d shard results and %d guest results parsed" % (
    len(shard_rows), len(client_rows)))
check(coord.get("bus") == "tcp" and all(r.get("bus_id") == "tcp" for r in shard_rows),
      "the coordinator and every shard ran on the real TCP mesh broker bus",
      "(coord=%s shards=%s)" % (coord.get("bus"), ",".join(str(r.get("bus_id")) for r in shard_rows)))
check("MESH BROKER READY" in broker_text,
      "the Python TCP mesh broker started and logged MESH BROKER READY")
broker_line = first_line(broker_text, "MESH BROKER STATS ")
broker_row = kv(broker_line) if broker_line is not None else {}
broker_stats_ok = (broker_line is not None
                   and int(num(broker_row, "delivered", 0)) > 0
                   and int(num(broker_row, "clients", -1)) >= 0)
check(broker_stats_ok,
      "the broker printed MESH BROKER STATS on shutdown (fan-out counters + cost)",
      "(published=%s delivered=%s subscriptions=%s topics=%s clients=%s cpu_ms=%s rss_kb=%s)" % (
          broker_row.get("published"), broker_row.get("delivered"),
          broker_row.get("subscriptions"), broker_row.get("topics"),
          broker_row.get("clients"), broker_row.get("cpu_ms"), broker_row.get("rss_kb")))
check(noise_total == 0,
      "engine log stayed clean: no Invalid target peer or Unable to send packet lines",
      "(invalid_target_peer=%d unable_to_send_packet=%d total=%d)" % (
          noise_counts["invalid_target_peer"],
          noise_counts["unable_to_send_packet"], noise_total))
check(all(int(num(r, "cap", 0)) == cps for r in shard_rows)
      and all(int(num(r, "base_cap", 0)) == base_cap for r in shard_rows),
      "every shard process advertises the requested %d-seat cap (base NetworkManager default %d)" % (cps, base_cap),
      "(per-shard cap=%s base_cap=%s)" % (
          ",".join(str(r.get("cap")) for r in shard_rows),
          ",".join(str(r.get("base_cap")) for r in shard_rows)))

# --- seats and guests ------------------------------------------------------
peaks = [int(num(r, "peak_peers", 0)) for r in shard_rows]
peak_sum = sum(peaks)
joins_sum = sum(int(num(r, "joins", 0)) for r in shard_rows)
leaves_sum = sum(int(num(r, "leaves", 0)) for r in shard_rows)
shard_roster_adds = sum(int(num(r, "roster_adds", 0)) for r in shard_rows)
shard_roster_removes = sum(int(num(r, "roster_removes", 0)) for r in shard_rows)
guest_joins = sum(int(num(r, "joins", 0)) for r in client_rows)
guest_leaves = sum(int(num(r, "leaves", 0)) for r in client_rows)
guest_failures = sum(int(num(r, "failures", 0)) for r in client_rows)
churn_on = churn == "1"
check(all(p == cps for p in peaks) and peak_sum == total_clients,
      "each shard seated %d real ENet clients (sum peak peers == %d)" % (cps, total_clients),
      "(per-shard peaks %s)" % ",".join(str(p) for p in peaks))
if churn_on:
    per_guest_min = total_clients if combined_guest else cps
    check(guest_joins > total_clients
          and all(int(num(r, "joins", 0)) > per_guest_min for r in client_rows),
          "guest churn was real: every guest process left and rejoined peers",
          "(guest_processes=%d combined=%s client joins %d > %d, client leaves %d, shard joins %d, shard leaves %d)" % (
              len(client_rows), combined_guest, guest_joins, total_clients,
              guest_leaves, joins_sum, leaves_sum))
else:
    per_guest_exact = total_clients if combined_guest else cps
    check(guest_joins == total_clients
          and all(int(num(r, "joins", 0)) == per_guest_exact for r in client_rows),
          "every guest process joined all of its %d peers" % per_guest_exact,
          "(guest_processes=%d combined=%s client joins %d, shard joins %d)" % (
              len(client_rows), combined_guest, guest_joins, joins_sum))
if combined_guest:
    check(all(int(num(r, "target_ports", 0)) == shards for r in client_rows),
          "the combined guest process held peers for all %d shard ports" % shards,
          "(target_ports=%s)" % ",".join(str(r.get("target_ports")) for r in client_rows))
else:
    check(all(int(num(r, "target_ports", 0)) == 1 for r in client_rows),
          "each guest process held peers for one shard port",
          "(target_ports=%s)" % ",".join(str(r.get("target_ports")) for r in client_rows))
if churn_on:
    # Under churn a peer can reconnect while all 100 seats are occupied (an
    # old close still in flight); NetworkManager's bounded join queue may
    # time out and refuse it, and the guest retries after its gap. Count those
    # honestly and keep them bounded: at most 1 percent of successful joins.
    check(guest_failures * 100 <= guest_joins,
          "guest churn retries stayed bounded: refusals/timeouts are at most 1 percent of joins",
          "(failures %d, joins %d)" % (guest_failures, guest_joins))
else:
    check(guest_failures == 0, "no guest connect failures", "(failures %d)" % guest_failures)
if stall_on:
    check(guest_failures == 0, "stall run had no guest join failures",
          "(failures=%d joins=%d)" % (guest_failures, guest_joins))
check(shard_roster_adds == joins_sum and shard_roster_removes == leaves_sum,
      "every shard join/leave published one roster add/remove to the coordinator",
      "(joins %d roster_adds %d, leaves %d roster_removes %d)" % (
          joins_sum, shard_roster_adds, leaves_sum, shard_roster_removes))
if churn_on:
    check(all(int(num(r, "leaves", 0)) > 0 for r in shard_rows) and shard_roster_removes > 0,
          "every shard's ENet server saw real client departures during churn",
          "(shard leaves %s, roster_removes %d)" % (
              ",".join(str(r.get("leaves")) for r in shard_rows), shard_roster_removes))

# --- registry and roster ---------------------------------------------------
shards_seen = int(num(coord, "shards_seen", 0))
roster_peak = int(num(coord, "roster_peak", 0))
check(shards_seen == shards,
      "the coordinator mesh registry saw all %d shard processes" % shards,
      "(shards_seen=%d, final registered=%s)" % (shards_seen, coord.get("registered_shards")))
if churn_on:
    check((total_clients * 9) // 10 <= roster_peak <= total_clients,
          "the coordinator roster held the churn crowd: peak is at least 90 percent and at most 100 percent of the %d real seats" % total_clients,
          "(roster_peak=%d; exact total is not required under churn because leaves can land before the last join)" % roster_peak)
else:
    check(roster_peak == total_clients,
          "the coordinator roster reached all %d real player seats" % total_clients,
          "(roster_peak=%d)" % roster_peak)

# --- real cross-shard routing ----------------------------------------------
routed = int(num(coord, "routed_total", 0))
dropped = int(num(coord, "dropped_total", 0))
by_player = int(num(coord, "by_player_total", 0))
by_shard = int(num(coord, "by_shard_total", 0))
roster_msgs = int(num(coord, "roster_messages", 0))
emitted = sum(int(num(r, "route_emitted", 0)) for r in shard_rows)
received = sum(int(num(r, "routed_received", 0)) for r in shard_rows)
foreign = sum(int(num(r, "routed_foreign", 0)) for r in shard_rows)
pub_fail = sum(int(num(r, "route_publish_fail", 0)) for r in shard_rows)

check(emitted > 0 and pub_fail == 0,
      "shards emitted route requests into coordinator:route",
      "(emitted=%d publish_fail=%d self_routed=%s)" % (emitted, pub_fail, self_routed))
check(routed + dropped == emitted,
      "every emitted route request was either routed or counted dropped",
      "(emitted=%d routed=%d dropped=%d)" % (emitted, routed, dropped))
check(dropped == 0, "the coordinator dropped no route requests",
      "(dropped=%d)" % dropped)
check(received == routed,
      "every routed event reached its target shard process",
      "(coordinator routed=%d sum shard received=%d)" % (routed, received))
same_source = sum(int(num(r, "routed_same_source", 0)) for r in shard_rows)
if self_routed:
    check(foreign == 0 and same_source == received
          and all(int(num(r, "routed_received", 0)) > 0 for r in shard_rows),
          "every routed event returned to the same shard process (self-routed rung, NOT cross-shard traffic)",
          "(same_source=%d foreign=%d received=%d per-shard=%s)" % (
              same_source, foreign, received,
              ",".join(str(r.get("routed_received")) for r in shard_rows)))
else:
    check(foreign == received and all(int(num(r, "routed_received", 0)) > 0 for r in shard_rows),
          "every received event came from another shard process (real cross-shard traffic)",
          "(foreign=%d received=%d per-shard=%s)" % (
              foreign, received, ",".join(str(r.get("routed_received")) for r in shard_rows)))
check(by_player > 0 and by_shard > 0,
      "the coordinator resolved routes both by player roster and by explicit target shard",
      "(by_player=%d by_shard=%d roster_messages=%d)" % (by_player, by_shard, roster_msgs))
if events_per_sec > 0:
    check(routed >= int(total_events_target * 0.4),
          "routed traffic reached the target event rate for the measured rung",
          "(routed=%d, target events for run>=%d = %d/s x %ds minus join ramp)" % (
              routed, int(total_events_target * 0.4), shards * events_per_sec, int(seconds)))

# --- coordinator tick budget -----------------------------------------------
budget_ms = num(coord, "budget_ms", 50.0)
budget_us = int(round(budget_ms * 1000.0))
tick_p50 = num(coord, "tick_p50_us", -1)
tick_p99 = num(coord, "tick_p99_us", -1)
tick_max = num(coord, "tick_max_us", -1)
ticks = int(num(coord, "ticks", 0))
over = int(num(coord, "tick_over_budget", 0))
check(budget_us == 50000,
      "the coordinator tick budget is 50 ms (20 Hz tick interval)",
      "(budget_us=%d)" % budget_us)
route_ticks = int(num(coord, "route_ticks", 0))
route_p50 = num(coord, "route_tick_p50_us", -1)
route_p99 = num(coord, "route_tick_p99_us", -1)
route_max = num(coord, "route_tick_max_us", -1)
route_over = int(num(coord, "route_tick_over_budget", 0))
check(route_ticks > 0,
      "the coordinator tick processed route traffic at the target load",
      "(route_ticks=%d routed=%d dropped=%d self_routed=%s)" % (
          route_ticks, routed, dropped, self_routed))
if stall_on:
    # The injected freeze may make exactly one tick exceed 50 ms (or appear
    # only as a gap when the process is frozen between ticks). The recovery
    # gate is the separate post-stall tick set checked below.
    check(0 <= route_p50 <= budget_us and 0 <= route_p99 <= budget_us,
          "stall run: coordinator route-tick p99 is under 50 ms (all-tick over reported; recovery gate below)",
          "(route_tick_p50=%.3f ms route_tick_p99=%.3f ms max=%.3f ms over=%d/%d)" % (
              route_p50 / 1000.0, route_p99 / 1000.0, route_max / 1000.0,
              route_over, route_ticks))
    check(0 <= tick_p50 <= budget_us and 0 <= tick_p99 <= budget_us,
          "stall run: coordinator tick p99 is under 50 ms (all-tick over reported; recovery gate below)",
          "(p50=%.3f ms p99=%.3f ms max=%.3f ms over=%d/%d)" % (
              tick_p50 / 1000.0, tick_p99 / 1000.0, tick_max / 1000.0, over, ticks))
else:
    check(0 <= route_p50 <= budget_us and 0 <= route_p99 <= budget_us and route_over == 0,
          "the coordinator tick budget holds at target load: route-tick p50 and p99 are under 50 ms with 0 ticks over",
          "(route_tick_p50=%.3f ms route_tick_p99=%.3f ms max=%.3f ms over=%d/%d)" % (
              route_p50 / 1000.0, route_p99 / 1000.0, route_max / 1000.0,
              route_over, route_ticks))
    check(0 <= tick_p50 <= budget_us and 0 <= tick_p99 <= budget_us and over == 0,
          "the coordinator tick budget holds over all ticks: p50 and p99 are under 50 ms with 0 ticks over",
          "(p50=%.3f ms p99=%.3f ms max=%.3f ms over=%d/%d)" % (
              tick_p50 / 1000.0, tick_p99 / 1000.0, tick_max / 1000.0, over, ticks))
coord_stall_seen = int(num(coord, "stall_seen", 0))
coord_stall_gap = int(num(coord, "stall_gap_max_us", 0))
coord_post_ticks = int(num(coord, "post_stall_ticks", 0))
coord_post_p99 = num(coord, "post_stall_tick_p99_us", -1)
coord_post_max = num(coord, "post_stall_tick_max_us", -1)
coord_post_over = int(num(coord, "post_stall_tick_over_budget", 0))
coord_rec_ticks = int(num(coord, "recovery_ticks", 0))
coord_rec_p99 = num(coord, "recovery_tick_p99_us", -1)
coord_rec_max = num(coord, "recovery_tick_max_us", -1)
coord_rec_over = int(num(coord, "recovery_tick_over_budget", 0))
min_stall_gap = max(stall_gap_us, int(stall_ms * 1000 * 0.7)) if stall_on else 0
if stall_on:
    check(coord_stall_seen == 1 and coord_stall_gap >= min_stall_gap,
          "coordinator observed the injected freeze",
          "(stall_seen=%d stall_gap_max_us=%d threshold_us=%d min_expected_gap_us=%d)" % (
              coord_stall_seen, coord_stall_gap, stall_gap_us, min_stall_gap))
    check(coord_rec_ticks >= 20 and coord_rec_p99 >= 0 and coord_rec_p99 <= budget_us
          and coord_rec_max <= budget_us and coord_rec_over == 0,
          "coordinator had no tick burst over 50 ms in the first 20 ticks after the stall",
          "(recovery_ticks=%d recovery_p99=%.3f ms recovery_max=%.3f ms recovery_over=%d)" % (
              coord_rec_ticks, coord_rec_p99 / 1000.0, coord_rec_max / 1000.0,
              coord_rec_over))
    check(coord_post_ticks >= coord_rec_ticks and coord_post_p99 >= 0 and coord_post_p99 <= budget_us,
          "coordinator post-stall ticks keep p99 under 50 ms (full tail max/over reported honestly)",
          "(post_stall_ticks=%d post_stall_p99=%.3f ms post_stall_max=%.3f ms post_stall_over=%d)" % (
              coord_post_ticks, coord_post_p99 / 1000.0, coord_post_max / 1000.0,
              coord_post_over))

# --- informational summary -------------------------------------------------
shard_tick_p50 = max([num(r, "tick_p50_us", -1) for r in shard_rows] or [-1])
shard_tick_p99 = max([num(r, "tick_p99_us", -1) for r in shard_rows] or [-1])
shard_tick_max = max([num(r, "tick_max_us", -1) for r in shard_rows] or [-1])
shard_over = sum(int(num(r, "tick_over_budget", 0)) for r in shard_rows)
shard_ticks = sum(int(num(r, "ticks", 0)) for r in shard_rows)
check(shard_tick_p99 >= 0 and shard_tick_p99 <= budget_us,
      "every shard tick p99 is under 50 ms (peer work is sliced; individual over-50 ticks are reported, not hidden)",
      "(shard_tick_p99_max=%.1f us shard_tick_max=%.1f us over=%d/%d)" % (
          shard_tick_p99, shard_tick_max, shard_over, shard_ticks))
if stall_on:
    stalled = shard_rows[stall_shard_index - 1]
    stalled_seen = int(num(stalled, "stall_seen", 0))
    stalled_gap = int(num(stalled, "stall_gap_max_us", 0))
    stalled_post_ticks = int(num(stalled, "post_stall_ticks", 0))
    stalled_post_p99 = num(stalled, "post_stall_tick_p99_us", -1)
    stalled_post_max = num(stalled, "post_stall_tick_max_us", -1)
    stalled_post_over = int(num(stalled, "post_stall_tick_over_budget", 0))
    stalled_rec_ticks = int(num(stalled, "recovery_ticks", 0))
    stalled_rec_p99 = num(stalled, "recovery_tick_p99_us", -1)
    stalled_rec_max = num(stalled, "recovery_tick_max_us", -1)
    stalled_rec_over = int(num(stalled, "recovery_tick_over_budget", 0))
    check(stalled_seen == 1 and stalled_gap >= min_stall_gap,
          "stalled shard observed the injected freeze",
          "(shard_%d stall_seen=%d stall_gap_max_us=%d min_expected_gap_us=%d)" % (
              stall_shard_index, stalled_seen, stalled_gap, min_stall_gap))
    check(stalled_rec_ticks >= 20 and stalled_rec_p99 >= 0 and stalled_rec_p99 <= budget_us
          and stalled_rec_max <= budget_us and stalled_rec_over == 0,
          "stalled shard had no tick burst over 50 ms in the first 20 ticks after the stall",
          "(shard_%d recovery_ticks=%d recovery_p99=%.3f ms recovery_max=%.3f ms recovery_over=%d)" % (
              stall_shard_index, stalled_rec_ticks, stalled_rec_p99 / 1000.0,
              stalled_rec_max / 1000.0, stalled_rec_over))
    check(stalled_post_ticks >= stalled_rec_ticks and stalled_post_p99 >= 0
          and stalled_post_p99 <= budget_us,
          "stalled shard post-stall ticks keep p99 under 50 ms (full tail max/over reported honestly)",
          "(shard_%d post_stall_ticks=%d post_stall_p99=%.3f ms post_stall_max=%.3f ms post_stall_over=%d)" % (
              stall_shard_index, stalled_post_ticks, stalled_post_p99 / 1000.0,
              stalled_post_max / 1000.0, stalled_post_over))
    bad_rec = []
    for idx, r in enumerate(shard_rows, 1):
        rt = int(num(r, "recovery_ticks", 0))
        if rt > 0:
            rp99 = num(r, "recovery_tick_p99_us", -1)
            rmax = num(r, "recovery_tick_max_us", -1)
            rover = int(num(r, "recovery_tick_over_budget", 0))
            if rp99 < 0 or rp99 > budget_us or rmax > budget_us or rover != 0:
                bad_rec.append("shard_%d:recovery_ticks=%d:p99=%.1f:max=%.1f:over=%d" % (
                    idx, rt, rp99, rmax, rover))
    check(not bad_rec, "no shard had a tick over 50 ms in the first 20 ticks after a stall",
          "(bad=%s)" % (",".join(bad_rec) if bad_rec else "none"))
guest_join_p50 = max([num(r, "join_p50_ms", -1) for r in client_rows] or [-1])
guest_join_p99 = max([num(r, "join_p99_ms", -1) for r in client_rows] or [-1])
guest_join_max = max([num(r, "join_max_ms", -1) for r in client_rows] or [-1])
coord_rss = int(num(coord, "rss_kb", -1))
shard_rss = sum(int(num(r, "rss_kb", 0)) for r in shard_rows)
guest_rss = sum(int(num(r, "rss_kb", 0)) for r in client_rows)
print("[meshscale] target: shards=%d clients_per_shard=%d total_real_clients=%d full_target_clients=5000 events_per_sec_per_shard=%d total_events_per_sec=%d events_target_for_run=%d churn=%s aoi_radius=%s delta=%s base_cap=%d seat_cap=%d broker_host=%s broker_bind=%s broker_port=%s guest_host=%s guest_project=%s guest_script=%s combined_guest=%s self_routed=%s other_nice=%s tick_slice_us=%s" % (
    shards, cps, total_clients, events_per_sec, shards * events_per_sec,
    total_events_target, "on" if churn_on else "off", aoi_radius,
    delta, base_cap, cps, broker_host, broker_bind, broker_port, guest_host,
    guest_project, guest_script, combined_guest, self_routed, other_nice,
    tick_slice_us))
print("[meshscale] churn: enabled=%s guest_joins=%d guest_leaves=%d guest_failures=%d shard_joins=%d shard_leaves=%d roster_adds=%d roster_removes=%d roster_peak=%d" % (
    churn_on, guest_joins, guest_leaves, guest_failures, joins_sum,
    leaves_sum, shard_roster_adds, shard_roster_removes, roster_peak))
print("[meshscale] seats/routing: peak_peers_sum=%d client_joins=%d client_failures=%d shards_seen=%d roster_peak=%d emitted=%d coordinator_routed=%d dropped=%d by_player=%d by_shard=%d roster_messages=%d batch_max=%s received=%d foreign=%d same_source=%d self_routed=%d" % (
    peak_sum, guest_joins, guest_failures, shards_seen, roster_peak,
    emitted, routed, dropped, by_player, by_shard, roster_msgs,
    coord.get("batch_max"), received, foreign, same_source, self_routed))
print("[meshscale] coordinator tick_us: p50=%s p99=%s max=%s over_budget=%d/%d budget_us=%d gap_max_us=%s" % (
    coord.get("tick_p50_us"), coord.get("tick_p99_us"), coord.get("tick_max_us"),
    over, ticks, budget_us, coord.get("tick_gap_max_us")))
print("[meshscale] coordinator route-tick_us: p50=%s p99=%s max=%s over_budget=%d/%d budget_us=%d" % (
    coord.get("route_tick_p50_us"), coord.get("route_tick_p99_us"),
    coord.get("route_tick_max_us"), route_over, route_ticks, budget_us))
print("[meshscale] coordinator phase_max_us: ingest=%s poll=%s route=%s publish=%s" % (
    coord.get("phase_ingest_max_us"), coord.get("phase_poll_max_us"),
    coord.get("phase_route_max_us"), coord.get("phase_publish_max_us")))
shard_deferred = sum(int(num(r, "tick_slices_deferred", 0)) for r in shard_rows)
shard_deferred_peers_max = max([num(r, "tick_peers_deferred_max", -1) for r in shard_rows] or [-1])
shard_deferred_peers_total = sum(int(num(r, "tick_peers_deferred_total", 0)) for r in shard_rows)
shard_processed_total = sum(int(num(r, "tick_processed_total", 0)) for r in shard_rows)
shard_slice_budget = max([num(r, "tick_slice_budget_us", -1) for r in shard_rows] or [-1])
print("[meshscale] shards tick_us: p50_max=%.1f p99_max=%.1f max=%.1f over_budget_total=%d/%d" % (
    shard_tick_p50, shard_tick_p99, shard_tick_max, shard_over, shard_ticks))
if stall_on:
    _st = shard_rows[stall_shard_index - 1]
    print("[meshscale] stall: coordinator_seen=%d coordinator_gap_us=%d coordinator_recovery_ticks=%s coordinator_recovery_p99_us=%s coordinator_recovery_max_us=%s coordinator_recovery_over=%s coordinator_post_ticks=%s coordinator_post_p99_us=%s coordinator_post_max_us=%s coordinator_post_over=%s shard_index=%d shard_seen=%s shard_gap_us=%s shard_recovery_ticks=%s shard_recovery_p99_us=%s shard_recovery_max_us=%s shard_recovery_over=%s shard_post_ticks=%s shard_post_p99_us=%s shard_post_max_us=%s shard_post_over=%s" % (
        coord_stall_seen, coord_stall_gap, coord.get("recovery_ticks"),
        coord.get("recovery_tick_p99_us"), coord.get("recovery_tick_max_us"),
        coord.get("recovery_tick_over_budget"), coord.get("post_stall_ticks"),
        coord.get("post_stall_tick_p99_us"), coord.get("post_stall_tick_max_us"),
        coord.get("post_stall_tick_over_budget"), stall_shard_index,
        _st.get("stall_seen"), _st.get("stall_gap_max_us"),
        _st.get("recovery_ticks"), _st.get("recovery_tick_p99_us"),
        _st.get("recovery_tick_max_us"), _st.get("recovery_tick_over_budget"),
        _st.get("post_stall_ticks"), _st.get("post_stall_tick_p99_us"),
        _st.get("post_stall_tick_max_us"), _st.get("post_stall_tick_over_budget")))
print("[meshscale] shards slice: budget_us=%.0f ticks_deferred=%d peers_deferred_max=%d peers_deferred_total=%d processed_total=%d" % (
    shard_slice_budget, shard_deferred, shard_deferred_peers_max,
    shard_deferred_peers_total, shard_processed_total))
print("[meshscale] guests: joins=%d leaves=%d failures=%d join_p50_ms_max=%s join_p99_ms_max=%s join_max_ms=%s" % (
    guest_joins, guest_leaves, guest_failures, guest_join_p50, guest_join_p99, guest_join_max))
total_rss = coord_rss + shard_rss + guest_rss
per_client_kb = total_rss / float(total_clients) if total_clients > 0 else -1.0
print("[meshscale] memory: coordinator_rss_kb=%d shards_rss_kb_sum=%d guests_rss_kb_sum=%d total_rss_kb=%d per_client_kb=%.1f broker_rss_kb=%s" % (
    coord_rss, shard_rss, guest_rss, total_rss, per_client_kb,
    broker_row.get("rss_kb")))
print("[meshscale] broker: published=%s delivered=%s subscriptions=%s topics=%s clients=%s cpu_ms=%s rss_kb=%s" % (
    broker_row.get("published"), broker_row.get("delivered"),
    broker_row.get("subscriptions"), broker_row.get("topics"),
    broker_row.get("clients"), broker_row.get("cpu_ms"),
    broker_row.get("rss_kb")))
print("[meshscale] engine_noise: invalid_target_peer=%d unable_to_send_packet=%d total=%d" % (
    noise_counts["invalid_target_peer"], noise_counts["unable_to_send_packet"],
    noise_total))

if FAIL:
    print("MESH SCALE HARNESS: FAIL (%d checks failed)" % len(FAIL))
    sys.exit(1)
print("MESH SCALE HARNESS: PASS")
PY
