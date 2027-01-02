#!/bin/sh
# lane_guard.sh -- run one heavy lane command inside a measured budget.
#
# A lane box has 4 cores, ~15 GiB of RAM with no swap, and a disk shared with
# the agent server and code-server. A 100-client soak, a full test sweep or a
# crashed engine can eat any of the three without a word, and the workspace
# then dies orchestrator-side ("sandbox no longer available") with nothing in
# its own log to say why. This wrapper turns all three into hard, printed
# bounds:
#
#   memory -- the total RSS of the command's process tree is polled every
#             POLL_S seconds; over --rss-mb the tree is killed and the verdict
#             names the peak. Default 8192 MiB (half the box), because a
#             single worker boot is ~1.5 GiB and the runner runs two.
#   disk   -- free space on the repo's filesystem is polled with the same
#             tick; under --disk-min-mb the tree is killed. Default 2048 MiB.
#   files  -- ulimit -f 262144 caps any single log file at 256 MiB (a runaway
#             per-frame print dies with SIGXFSZ instead of eating the disk) and
#             ulimit -c 0 stops a segfaulting engine from writing a multi-GB
#             core into / (this box's core_pattern is /core.%e.%p.%t).
#
# Usage:
#   sh scripts/lane_guard.sh check                  # budgets + what is running now
#   sh scripts/lane_guard.sh prune [--dry-run]      # delete expired logs/artifacts
#   sh scripts/lane_guard.sh reap [--dry-run]       # kill leftover harness processes
#   sh scripts/lane_guard.sh run [opts] -- <command>
#     --rss-mb N        kill the tree above N MiB total RSS (default 8192)
#     --disk-min-mb N   kill the tree under N MiB free on the repo fs (default 2048)
#     --label L         name printed in the verdict (default: the command)
#     --log PATH        tee stdout+stderr into PATH (capped by ulimit -f)
#
# The wrapper never matches processes by pattern: `reap` walks /proc and kills
# only PIDs whose cmdline carries one of the scale-harness script paths below.
set -u

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
LOG_DIR=${LANE_LOG_DIR:-$ROOT_DIR/.lane-logs}
POLL_S=${LANE_POLL_S:-2}
RSS_MB_DEFAULT=8192
DISK_MIN_MB_DEFAULT=2048
## Logs older than this many days are pruned. The runner keeps its own /tmp
## sweep (1 day); this one covers the lane's own log dir and captures.
LOG_KEEP_DAYS=${LANE_LOG_KEEP_DAYS:-2}
CAPTURE_KEEP_DAYS=${LANE_CAPTURE_KEEP_DAYS:-2}
## Only these cmdlines are reaped. They are unambiguous: each is a scale
## harness entry script that a finished run always kills on its own, so a
## survivor is a leaked process from a killed run.
REAP_MATCH='mesh_shard.gd|mesh_packed_shard.gd|mesh_coordinator.gd|nm_scale_client.gd|mesh-broker/main.py'

say() { echo "[guard] $*"; }
die() { echo "[guard] ERROR: $*" >&2; exit 2; }

mem_total_mb() {
    awk '/^MemTotal:/ { printf "%d", $2 / 1024 }' /proc/meminfo
}
mem_avail_mb() {
    awk '/^MemAvailable:/ { printf "%d", $2 / 1024 }' /proc/meminfo
}
disk_free_mb() {
    df -Pm "$1" | awk 'NR == 2 { print $4 }'
}
dir_mb() {
    if [ -d "$1" ]; then du -sm "$1" 2>/dev/null | awk '{ print $1 + 0 }'; else echo 0; fi
}
## Sum VmRSS over a process group (the tree setsid put in one group).
group_rss_mb() {
    pgid=$1
    total_kb=0
    for stat in /proc/[0-9]*/stat; do
        [ -r "$stat" ] || continue
        set -- $(cat "$stat" 2>/dev/null) || continue
        [ "$5" = "$pgid" ] || continue
        pid=$(basename "$(dirname "$stat")")
        rss=$(awk '/^VmRSS:/ { print $2 }' "/proc/$pid/status" 2>/dev/null)
        [ -n "$rss" ] && total_kb=$((total_kb + rss))
    done
    echo $((total_kb / 1024))
}
group_pids() {
    pgid=$1
    for stat in /proc/[0-9]*/stat; do
        [ -r "$stat" ] || continue
        set -- $(cat "$stat" 2>/dev/null) || continue
        [ "$5" = "$pgid" ] && basename "$(dirname "$stat")"
    done
}

cmd_check() {
    cores=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo '?')
    total=$(mem_total_mb)
    avail=$(mem_avail_mb)
    free_repo=$(disk_free_mb "$ROOT_DIR")
    free_root=$(disk_free_mb /)
    say "cores=$cores mem_total=${total}MiB mem_available=${avail}MiB"
    say "disk: repo_fs_free=${free_repo}MiB root_free=${free_root}MiB"
    say "budgets: rss_cap=${LANE_RSS_MB:-$RSS_MB_DEFAULT}MiB disk_floor=${LANE_DISK_MIN_MB:-$DISK_MIN_MB_DEFAULT}MiB per_file_ulimit=262144KiB core_dumps=off"
    godot_procs=0
    godot_rss_kb=0
    leaked=''
    for stat in /proc/[0-9]*/stat; do
        [ -r "$stat" ] || continue
        pid=$(basename "$(dirname "$stat")")
        cmdline=$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null) || continue
        case "$cmdline" in
            *godot*)
                godot_procs=$((godot_procs + 1))
                rss=$(awk '/^VmRSS:/ { print $2 }' "/proc/$pid/status" 2>/dev/null)
                [ -n "${rss:-}" ] && godot_rss_kb=$((godot_rss_kb + rss))
                ;;
        esac
        if printf '%s' "$cmdline" | grep -Eq "$REAP_MATCH"; then
            leaked="$leaked $pid"
        fi
    done
    say "godot_processes=$godot_procs godot_rss=$((godot_rss_kb / 1024))MiB"
    if [ -n "$leaked" ]; then
        say "LEAKED harness processes (run 'reap'):$leaked"
    else
        say "no leaked harness processes"
    fi
    say "logs: lane=$(dir_mb "$LOG_DIR")MiB tmp_syn=$(du -cm /tmp/syn_*.log 2>/dev/null | tail -1 | awk '{print $1 + 0}')MiB"
    say "captures=$(dir_mb "$ROOT_DIR/game/captures")MiB reports=$(dir_mb "$ROOT_DIR/labs/tasks/reports")MiB"
}

cmd_prune() {
    dry=0
    [ "${1:-}" = "--dry-run" ] && dry=1
    before=$(disk_free_mb /)
    deleted=0
    prune_find() {
        dir=$1
        shift
        [ -d "$dir" ] || return 0
        set -- "$dir" "$@"
        if [ "$dry" = "1" ]; then
            find "$@" -print 2>/dev/null | while read -r f; do say "would delete $f"; done
        else
            find "$@" -delete 2>/dev/null
        fi
    }
    prune_find /tmp -maxdepth 1 -name 'syn_*.log' -mtime +1
    prune_find /tmp -maxdepth 1 -name 'mesh_*.log' -mtime +1
    prune_find /tmp -maxdepth 1 -name 'mesh_stop.*' -mtime +1
    prune_find /tmp -maxdepth 1 -name 'syn_scale*' -mtime +1
    prune_find "$LOG_DIR" -maxdepth 1 -name '*.log' -mtime +"$LOG_KEEP_DAYS"
    prune_find "$ROOT_DIR/game/captures" -type f -mtime +"$CAPTURE_KEEP_DAYS"
    if [ "$dry" = "0" ]; then
        after=$(disk_free_mb /)
        say "pruned (kept logs <${LOG_KEEP_DAYS}d, captures <${CAPTURE_KEEP_DAYS}d): freed $((after - before))MiB, root_free=${after}MiB"
    fi
}

cmd_reap() {
    dry=0
    [ "${1:-}" = "--dry-run" ] && dry=1
    me=$$
    found=0
    for stat in /proc/[0-9]*/stat; do
        [ -r "$stat" ] || continue
        pid=$(basename "$(dirname "$stat")")
        [ "$pid" = "$me" ] && continue
        cmdline=$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null) || continue
        printf '%s' "$cmdline" | grep -Eq "$REAP_MATCH" || continue
        found=$((found + 1))
        if [ "$dry" = "1" ]; then
            say "would kill $pid: $(printf '%s' "$cmdline" | cut -c1-120)"
        else
            say "killing $pid: $(printf '%s' "$cmdline" | cut -c1-120)"
            kill "$pid" 2>/dev/null || true
        fi
    done
    say "reaped ${found} leftover harness process(es)"
}

cmd_run() {
    rss_cap=$RSS_MB_DEFAULT
    disk_floor=$DISK_MIN_MB_DEFAULT
    label=''
    log_path=''
    while [ $# -gt 0 ]; do
        case "$1" in
            --rss-mb) shift; rss_cap=${1:?--rss-mb needs a value} ;;
            --disk-min-mb) shift; disk_floor=${1:?--disk-min-mb needs a value} ;;
            --label) shift; label=${1:?--label needs a value} ;;
            --log) shift; log_path=${1:?--log needs a value} ;;
            --) shift; break ;;
            *) die "unknown option: $1" ;;
        esac
        shift
    done
    [ $# -gt 0 ] || die "no command (use: run -- <command>)"
    case "$rss_cap" in ''|*[!0-9]*) die "--rss-mb must be an integer" ;; esac
    case "$disk_floor" in ''|*[!0-9]*) die "--disk-min-mb must be an integer" ;; esac
    [ -n "$label" ] || label=$1

    avail=$(mem_avail_mb)
    free_repo=$(disk_free_mb "$ROOT_DIR")
    if [ "$avail" -lt "$rss_cap" ]; then
        die "refusing to start: ${avail}MiB available is under the ${rss_cap}MiB budget (another run is using the box)"
    fi
    if [ "$free_repo" -lt "$disk_floor" ]; then
        die "refusing to start: ${free_repo}MiB free is under the ${disk_floor}MiB floor (prune first)"
    fi
    mkdir -p "$LOG_DIR"

    started=$(date +%s)
    ## ulimit -f: any single file the tree writes dies at 256 MiB instead of
    ## filling the disk. ulimit -c 0: no core dump into / on a crash.
    if [ -n "$log_path" ]; then
        setsid sh -c 'ulimit -f 262144 2>/dev/null; ulimit -c 0 2>/dev/null; exec "$@"' _ "$@" >"$log_path" 2>&1 &
    else
        setsid sh -c 'ulimit -f 262144 2>/dev/null; ulimit -c 0 2>/dev/null; exec "$@"' _ "$@" &
    fi
    child=$!
    ## setsid makes the child a session leader, so its pgid is its own pid.
    pgid=$child
    peak_rss=0
    verdict=''
    while kill -0 "$child" 2>/dev/null; do
        sleep "$POLL_S"
        rss=$(group_rss_mb "$pgid")
        free_now=$(disk_free_mb "$ROOT_DIR")
        [ "$rss" -gt "$peak_rss" ] && peak_rss=$rss
        if [ "$rss" -gt "$rss_cap" ]; then
            verdict="KILLED: total RSS ${rss}MiB over the ${rss_cap}MiB cap"
            for pid in $(group_pids "$pgid"); do kill "$pid" 2>/dev/null || true; done
            break
        fi
        if [ "$free_now" -lt "$disk_floor" ]; then
            verdict="KILLED: ${free_now}MiB free under the ${disk_floor}MiB floor"
            for pid in $(group_pids "$pgid"); do kill "$pid" 2>/dev/null || true; done
            break
        fi
    done
    wait "$child" 2>/dev/null
    rc=$?
    elapsed=$(( $(date +%s) - started ))
    free_end=$(disk_free_mb "$ROOT_DIR")
    if [ -z "$verdict" ]; then
        verdict="ok (exit $rc)"
    fi
    say "run '${label}': ${verdict} wall=${elapsed}s peak_rss=${peak_rss}MiB disk_free_end=${free_end}MiB"
    case "$verdict" in
        ok*) return "$rc" ;;
        *) return 3 ;;
    esac
}

verb=${1:-}
[ $# -gt 0 ] && shift
case "$verb" in
    check) cmd_check ;;
    prune) cmd_prune "$@" ;;
    reap) cmd_reap "$@" ;;
    run) cmd_run "$@" ;;
    ''|-h|--help)
        awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"
        ;;
    *) die "unknown verb: $verb (check|prune|reap|run)" ;;
esac
