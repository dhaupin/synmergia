#!/usr/bin/env bash
# Synmergia Godot test runner -- THE runner (one implementation).
#
# Runs headless Godot tests and reports pass/fail per test. Tests exit 0 =
# pass, non-zero = fail; "resources still in use at exit" notes are benign.
#
# One script, four shapes:
#   named tests  -> run exactly those
#   --set NAME   -> a named set from scripts/testsets.conf (repeatable)
#   (no args)    -> the 'smoke' set: the <=90 s gate every change pays
#   --all        -> every test_*.gd (tests/ + the co-located core/frame/)
#
# The sets are DATA (scripts/testsets.conf), not a list in this file. To make
# a test run in CI, file it under a set there. --list-sets lists them,
# --dry-run prints what a selection resolves to without booting Godot, and
# --groups N prints a JSON matrix plan (round-robin, N groups) for CI.
# --lint-sets is the coverage gate: every runnable test on disk must be in a
# set or pinned in [untriaged], and every name a set declares must resolve.
#
# It runs them CONCURRENTLY when that helps and SERIALLY when that is
# faster, so there is ONE runner to remember, not two:
#   * one test, or JOBS=1 -> a single boot, no warm-import tax
#   * many tests          -> the .godot import is warmed ONCE, single-
#     threaded (a cold cache hit by N importers at once is the "abort only
#     under concurrent load" boot-noise class), then the boots run
#     JOBS-at-a-time. The timing-sensitive movement/terrain probes run
#     ALONE (JOBS=1) FIRST so CPU contention can never fake a movement
#     regression.
#
# Usage:
#   sh ./scripts/godot_test_runner.sh                          # smoke set
#   sh ./scripts/godot_test_runner.sh --set world --set smoke   # terrain work
#   sh ./scripts/godot_test_runner.sh --list-sets               # what exists
#   sh ./scripts/godot_test_runner.sh --set ui --dry-run        # resolve only
#   sh ./scripts/godot_test_runner.sh --lint-sets               # coverage gate
#   sh ./scripts/godot_test_runner.sh --groups 4 --set all      # matrix plan
#   sh ./scripts/godot_test_runner.sh --set all --record        # weigh tests
#   sh ./scripts/godot_test_runner.sh test_movement_profiles   # named tests
#   sh ./scripts/godot_test_runner.sh --all                    # every test_*.gd
#   GODOT_BIN=PATH   the engine binary (default: `godot` on PATH)
#   -j N / JOBS=N    concurrent godot boots (default 4; capped at 2x cores
#                    and by available RAM -- a worker is a full boot)
#   --resume FILE    ledger of already-PASSed names; they are skipped and
#                    new passes are APPENDED, so a killed run carries on:
#                    sh ./scripts/godot_test_runner.sh --resume /tmp/led
#   SKIP_WARM=1      skip the warm import (only safe on a warm cache)
#
# Dash-safe: `sh ./scripts/...` re-execs itself under bash (the concurrent
# workers need `export -f`).

set -u

# Bash-only (export -f + xargs workers): re-exec under bash when invoked
# through dash, so the `sh ./scripts/...` habit does not die on an illegal
# export.
if [ -z "${BASH_VERSION:-}" ]; then
exec bash "$0" "$@"
fi

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
GAME_DIR="${ROOT_DIR}/game"
JOBS=4

SETS_FILE="${ROOT_DIR}/scripts/testsets.conf"

# One set's names, one per line, @includes expanded (depth-limited). An
# unknown set is a hard error that names the alternatives -- a typo must not
# silently run nothing and exit 0.
resolve_set() {
local want="$1" depth="${2:-0}"
if [ "${depth}" -gt 4 ]; then
echo "[runner] set include too deep at '${want}'" >&2
return 1
fi
if [ ! -f "${SETS_FILE}" ]; then
echo "[runner] missing ${SETS_FILE}" >&2
return 1
fi
if ! grep -qx "\[${want}\]" "${SETS_FILE}"; then
echo "[runner] unknown set '${want}'. Known sets:" >&2
grep -oE "^\[[^]]+\]" "${SETS_FILE}" | tr -d '[]' | sed 's/^/  /' >&2
return 1
fi
# Validate includes in THIS shell: the awk|while pipeline below runs in a
# subshell, so a nested unknown @set could otherwise vanish silently.
for inc in $(awk -v want="[${want}]" '
{ sub(/#.*/, ""); gsub(/^[ \t]+|[ \t]+$/, "") }
$0 == want { inb = 1; next }
/^\[/ { inb = 0 }
inb && /^@/ { print substr($0, 2) }
' "${SETS_FILE}"); do
if ! grep -qx "\[${inc}\]" "${SETS_FILE}"; then
echo "[runner] set '${want}' includes unknown set '@${inc}'" >&2
return 1
fi
done
awk -v want="[${want}]" '
{ sub(/#.*/, ""); gsub(/^[ \t]+|[ \t]+$/, "") }
$0 == "" { next }
$0 == want { inb = 1; next }
/^\[/ { inb = 0 }
inb { print }
' "${SETS_FILE}" | while IFS= read -r line; do
case "${line}" in
@*) resolve_set "${line#@}" $((depth + 1)) ;;
*) printf '%s\n' "${line}" ;;
esac
done
}

# ---------------------------------------------------------------- args
resume_file=""
tests_named=""
want_sets=""
dry_run=0
lint_sets=0
groups_n=0
timings_out=""
est_n=0
while [ $# -gt 0 ]; do
case "$1" in
-j)
JOBS="${2:-}"
shift 2
[ "${JOBS:-}" = "0" ] && JOBS=1
;;
--resume)
resume_file="${2:-}"
shift 2
;;
--set)
[ -z "${2:-}" ] && { echo "[runner] --set needs a name (try --list-sets)"; exit 2; }
# [untriaged] is the RATCHET: names that run in NO set. It is a pin list, not a
# runnable set -- selecting it runs all of them, which is the opposite of the
# ratchet's promise ("CI does not run them"). That is not hypothetical: a PR
# that edited one pinned test pulled the whole pin list into its gate and went
# red on 181 tests it had never touched. Run a pin by NAME instead.
if [ "${2:-}" = "untriaged" ]; then
echo "[runner] 'untriaged' is the pin list, not a runnable set -- run a pin by name:"
echo "[runner]   sh ./scripts/godot_test_runner.sh <name> -j 1"
exit 2
fi
want_sets="${want_sets} ${2:-}"
shift 2
;;
--list-sets)
echo "[runner] sets in ${SETS_FILE}:"
awk '
{ sub(/#.*/, ""); gsub(/^[ \t]+|[ \t]+$/, "") }
$0 == "" { next }
/^\[/ { if (name != "") printf "  %-12s %3d entries\n", name, n; name = substr($0, 2, length($0) - 2); n = 0; next }
name != "" { n++ }
END { if (name != "") printf "  %-12s %3d entries\n", name, n }
' "${SETS_FILE}"
exit 0
;;
--dry-run)
dry_run=1
shift
;;
--lint-sets)
# Plan-only: does the set config still cover the suite? Three failures, all
# one class of bug -- a test that exists but never runs, or a name that runs
# nothing:
#   MISSING  a set names a test that resolves to no file
#   ORPHAN   a runnable test on disk that no set names and [untriaged] does
#            not pin (the ratchet: new debt is refused)
#   STALE    an [untriaged] entry that a set now names (delete the line)
lint_sets=1
shift
;;
--est)
# The plan's estimate for this group, printed beside the measured wall so
# drift shows up in the job log instead of in an archaeology session.
est_n="${2:-0}"
shift 2
;;
--record)
# Write each test's wall time to scripts/test_timings.txt so --groups can
# balance by cost instead of by count.
timings_out="${ROOT_DIR}/scripts/test_timings.txt"
shift
;;
--groups)
# Plan only: split the selection into N round-robin groups and print a JSON
# array for a GitHub Actions matrix. Needs no Godot (the plan job has none).
groups_n="${2:-4}"
shift 2
;;
--all)
# Every test_*.gd, including the co-located core/frame tests.
tests_named="$(cd "${GAME_DIR}" && find tests core/frame -name 'test_*.gd' -not -path '*/.*' | sed -e 's#^tests/##' -e 's#^core/frame/##' -e 's#\.gd$##' | sort)"
shift
;;
-*)
echo "[runner] unknown flag: $1"
exit 2
;;
*)
tests_named="${tests_named:+$tests_named }$1"
shift
;;
esac
done
# Cap: a worker is a full godot boot (derives spawn their own threads
# inside). Beyond ~2x cores the boot contentions outweigh the queueing.
NPROC=$(nproc 2>/dev/null || echo 2)
[ "${JOBS}" -lt 0 ] 2>/dev/null && JOBS=1
JOBS=$((JOBS + 0))
JOBS_MAX=$((NPROC * 2))
if [ "${JOBS}" -gt "${JOBS_MAX}" ]; then
echo "[runner] JOBS ${JOBS} > 2x cores (${JOBS_MAX}), capped"
JOBS="${JOBS_MAX}"
fi
# MEMORY CAP: a worker is a full godot boot (measured ~1-1.5 GiB peak);
# beyond what MemAvailable holds the box swaps and every worker crawls.
MEM_PER_JOB_MB=1536
MEM_AVAIL_MB=$(awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo 2>/dev/null || echo 0)
if [ "${MEM_AVAIL_MB}" -gt 0 ]; then
MEM_MAX=$((MEM_AVAIL_MB / MEM_PER_JOB_MB))
[ "${MEM_MAX}" -lt 1 ] && MEM_MAX=1
if [ "${JOBS}" -gt "${MEM_MAX}" ]; then
echo "[runner] JOBS ${JOBS} > RAM budget (${MEM_MAX} x ${MEM_PER_JOB_MB} MiB of ${MEM_AVAIL_MB} MiB), capped"
JOBS="${MEM_MAX}"
fi
fi

# ------------------------------------------------- timing-sensitive set
# A movement/terrain probe measures walked distance against a WALL-CLOCK or
# FRAME budget. Under CPU contention the measured frame rate drops and the
# budget expires early, so the probe fails even though the engine is fine.
# Verified: probe_planet_control_100m passes solo and at JOBS=1, but fails
# at JOBS>=2 with an identical "100 m walk reaches ~30 m (got 9.8)" -- the
# walk simply did not get its frames. These run ALONE (JOBS=1) ahead of the
# swarm so a timing artifact never reads as a regression. The heavy
# continent shards are NOT listed: their long boots dominate, and they are
# re-run by name when they flake.
SERIAL_SET="
probe_planet_control_100m
probe_stream_flow_100m
probe_globe_world
probe_planet_walk_20km
probe_planet_rebase_20km
probe_riding
probe_climb
probe_glider
probe_thermals
test_ui_alive
test_splash_to_play
test_interaction_pipeline
test_full_boot_live
playthrough_core
"

# The last two are the LIVE-SIM class, added after they flaked in the 4-way
# swarm while passing solo: test_full_boot_live ended its open-world horde
# "swept=false" on two consecutive PR runs (237 s under load, 160 s alone) and
# playthrough_core held attack presses for 150 physics frames and never landed
# the retry kill (170 s under load, 21 s alone, "1 kills, 0 drops live"). Both
# drive real-time frames rather than assertions about a data shape, so a
# starved runner reads as a regression. They are 3-4 minutes of the serial
# phase, which is cheaper than a red that looks like a branch defect.

# The last three are here for MEMORY, not timing: each drives `live_journey`,
# a real main_menu -> login -> lobby -> character_select -> world boot, which
# is several GiB of world on its own -- far past the 1.5 GiB MEM_PER_JOB_MB
# estimate the swarm budget uses. Four of them at once is how a sandbox dies
# with "no longer available" instead of a test failure.


# ------------------------------------------------------- resolve tests
# No named tests and no --set -> 'smoke'. A bare run must be CHEAP: a default
# that costs 30 minutes is a default people route around, and a routed-around
# default is how a suite stops being run at all.
if [ -z "${tests_named}" ] && [ -z "${want_sets// /}" ]; then
want_sets="smoke"
fi
if [ -z "${tests_named}" ]; then
for want in ${want_sets}; do
names="$(resolve_set "${want}")" || exit 2
tests_named="${tests_named} ${names}"
done
fi
# A name may live in several sets (smoke is a view over the areas), so the
# union of --set flags is deduped, order preserved.
tests_named="$(printf '%s\n' ${tests_named} | awk 'NF && !seen[$0]++')"

if [ "${groups_n}" -gt 0 ]; then
# Balance the cost that actually ADDS, not the weighted sum.
#
# A group's wall is serial_sum + parallel_sum/JOBS: the serial probes run
# alone, so their seconds are additive, while the rest overlap JOBS ways.
# LPT assigns the heaviest test first to whichever group would end up
# cheapest under that model, and the plan carries the estimate so every job
# log can show predicted against actual.
weights="${ROOT_DIR}/scripts/test_timings.txt"
printf '%s\n' "${tests_named}" | awk -v N="${groups_n}" -v wf="${weights}" -v DEF=6 -v serial="${SERIAL_SET}" -v J="${JOBS}" '
BEGIN {
nser = split(serial, sl, /[ \t\n]+/)
for (i = 1; i <= nser; i++) if (sl[i] != "") S[sl[i]] = 1
if (wf != "") {
while ((getline line < wf) > 0) {
sub(/#.*/, "", line)
gsub(/^[ \t]+|[ \t]+$/, "", line)
if (line == "") continue
split(line, a, /[ \t]+/)
if (a[1] != "" && a[2] != "") w[a[1]] = a[2] + 0
}
}
}
NF { n++; t[n] = $0; wt[n] = ($0 in w) ? w[$0] : DEF }
END {
if (n == 0) { print "[]"; exit }
if (N > n) N = n
# heaviest first, so the additive phase is placed before the filler
for (i = 2; i <= n; i++) {
key = wt[i]; kn = t[i]; j = i - 1
while (j >= 1 && (wt[j] < key || (wt[j] == key && t[j] > kn))) {
wt[j + 1] = wt[j]; t[j + 1] = t[j]; j--
}
wt[j + 1] = key; t[j + 1] = kn
}
for (i = 1; i <= n; i++) {
is_ser = (t[i] in S)
delta = is_ser ? wt[i] : wt[i] / J
best = 1; bestc = cost[1] + delta
for (k = 2; k <= N; k++) {
c = cost[k] + delta
if (c < bestc) { best = k; bestc = c }
}
if (is_ser) ser[best] += wt[i]; else par[best] += wt[i]
cost[best] = ser[best] + par[best] / J
grp[i] = best
}
json = "["
for (k = 1; k <= N; k++) {
s = ""
for (i = 1; i <= n; i++) if (grp[i] == k) s = s (s == "" ? "" : " ") t[i]
if (s != "") json = json "{\"name\":\"g" k "\",\"tests\":\"" s "\",\"est\":" int(cost[k] + 0.5) "},"
}
sub(/,$/, "", json)
print json "]"
}'
exit 0
fi

# ------------------------------------------------------- set coverage lint
# A runnable test is a SceneTree script: `extends SceneTree`, or the
# playthrough entry seam (tests/support/playthrough_entry.gd extends it, so
# playthrough_core.gd is runnable while its _runner.gd holds the body).
if [ "${lint_sets}" = "1" ]; then
tmp_decl="$(mktemp)"
tmp_disk="$(mktemp)"
tmp_untri="$(mktemp)"
tmp_known="$(mktemp)"
trap 'rm -f "${tmp_decl}" "${tmp_disk}" "${tmp_untri}" "${tmp_known}"' EXIT

for one_set in $(grep -oE '^\[[^]]+\]' "${SETS_FILE}" | tr -d '[]'); do
[ "${one_set}" = "untriaged" ] && continue
resolve_set "${one_set}" >>"${tmp_decl}" || exit 2
done
awk 'NF { sub(/^frame\//, ""); print }' "${tmp_decl}" | sort -u >"${tmp_decl}.n"
mv "${tmp_decl}.n" "${tmp_decl}"

# tests/support/ and tests/fixtures/ hold HARNESSES and SPECIMENS, not tests
# (support/slice_harness is the shared slice body, fixtures/vacuous_* are what
# test_vacuous_guard drives), so the scan skips both trees. A slice that
# extends the harness IS runnable, which the old rule missed: it only looked
# for `extends SceneTree`, so test_road_surface and test_water_surface (both
# `extends "res://tests/support/slice_harness.gd"`) were reported MISSING by
# every set that names them.
(cd "${GAME_DIR}" && find tests core/frame -name '*.gd' -not -path '*/.*' \
-not -path 'tests/support/*' -not -path 'tests/fixtures/*' \
| while IFS= read -r f; do
grep -qE 'extends SceneTree|slice_harness\.gd|playthrough_entry\.gd' "${f}" 2>/dev/null || continue
printf '%s\n' "${f}"
done) | sed -e 's#^tests/##' -e 's#^core/frame/##' -e 's#\.gd$##' | sort -u >"${tmp_disk}"

if grep -qx '\[untriaged\]' "${SETS_FILE}"; then
resolve_set untriaged 2>/dev/null | awk 'NF { sub(/^frame\//, ""); print }' | sort -u >"${tmp_untri}" || true
fi
cat "${tmp_decl}" "${tmp_untri}" | sort -u >"${tmp_known}"

missing_names="$(comm -23 "${tmp_decl}" "${tmp_disk}")"
orphan_names="$(comm -23 "${tmp_disk}" "${tmp_known}")"
stale_names="$(comm -12 "${tmp_decl}" "${tmp_untri}")"

n_decl=$(grep -c . "${tmp_decl}" || true)
n_disk=$(grep -c . "${tmp_disk}" || true)
n_untri=$(grep -c . "${tmp_untri}" || true)
echo "[runner] set lint: ${n_decl} names declared, ${n_disk} runnable tests on disk, ${n_untri} pinned [untriaged]"

lint_bad=0
for t in ${missing_names}; do
echo "[runner]   MISSING  ${t}  (a set names it; no such test resolves)"
lint_bad=1
done
for t in ${orphan_names}; do
echo "[runner]   ORPHAN   ${t}  (runs nowhere: add it to a set, or pin it in [untriaged])"
lint_bad=1
done
for t in ${stale_names}; do
echo "[runner]   STALE    ${t}  ([untriaged] lists it but a set now names it -- delete the line)"
lint_bad=1
done
if [ "${lint_bad}" = "1" ]; then
echo "[runner] set lint FAILED"
exit 1
fi
echo "[runner] set lint OK (every runnable test is in a set or pinned as untriaged)"
exit 0
fi

if [ "${dry_run}" = "1" ]; then
echo "[runner] ${want_sets:-(named)} resolves to:"
printf '%s\n' "${tests_named}" | sed 's/^/  /'
echo "[runner] $(printf '%s\n' "${tests_named}" | grep -c .) names, nothing run (--dry-run)"
exit 0
fi

# ------------------------------------------------------------ godot gate
# Every plan-only mode above (--list-sets, --dry-run, --groups, --lint-sets)
# has exited, so from here a real boot is coming and the engine must exist.
#
# GODOT_BIN is the documented knob (AGENTS.md: GODOT_BIN=~/godot-bin/godot
# scripts/godot_test_runner.sh) and the runner used to ignore it, requiring
# `godot` on PATH -- so a host that followed the docs got "godot not on PATH"
# and a host that passed GODOT_BIN got nothing. One name, resolved once,
# exported so the xargs workers see it.
GODOT_BIN="${GODOT_BIN:-godot}"
if ! command -v "${GODOT_BIN}" >/dev/null 2>&1 && [ ! -x "${GODOT_BIN}" ]; then
echo "[runner] godot not found (GODOT_BIN='${GODOT_BIN}', not on PATH either)."
echo "[runner] Install it, put it on PATH, or set GODOT_BIN=/path/to/godot."
exit 1
fi
export GODOT_BIN

# ---------------------------------------------------------------- laws
# THE DISK-HYGIENE LAW (the 2026-10-13 incident: a runaway probe log ate
# 4.4 GB and the disk-full truncation cost a day of terrain work):
# (1) any single log file dies at the 256 MB cap - the writes fail with
# SIGXFSZ visibly (the test fails, the disk survives); (2) regenerable
# syn_* logs older than a day are swept at startup. Tolerate a pre-set
# hard limit (a re-set can fail when a parent already lowered it).
ulimit -f 262144 2>/dev/null || true
find /tmp -maxdepth 1 -name 'syn_*.log' -mtime +1 -delete 2>/dev/null

# ------------------------------------------------- resume ledger skip
if [ -n "${resume_file}" ]; then
touch "${resume_file}"
names=""
skipped=0
for t in ${tests_named}; do
if grep -qx "${t}" "${resume_file}"; then
skipped=$((skipped + 1))
else
names="${names} ${t}"
fi
done
echo "[runner] resume ledger: skipping ${skipped} already-passed names"
tests_named="$(printf '%s\n' "${names}")"
fi
if [ -z "$(printf '%s' "${tests_named}" | tr -d '[:space:]')" ]; then
echo "[runner] 0 passed, 0 failed (nothing to run)"
exit 0
fi

n_tests=0
for t in ${tests_named}; do
n_tests=$((n_tests + 1))
done
echo "[runner] ${n_tests} tests, ${JOBS} jobs"

# ------------------------------------------- warm the import (1 boot)
# The warm import makes every CONCURRENT worker's cache lookups read-only.
# It only helps when boots actually overlap: a single test, or JOBS=1, runs
# one boot at a time and needs no warm-up.
need_warm=0
if [ "${JOBS}" -gt 1 ] && [ "${n_tests}" -gt 1 ]; then
need_warm=1
fi
if [ "${SKIP_WARM:-0}" = "1" ]; then
echo "[runner] warm import: skipped (SKIP_WARM=1)"
elif [ "${need_warm}" = "1" ]; then
warm_t0=$(date +%s)
"${GODOT_BIN}" --headless --path "${GAME_DIR}" --import >/tmp/syn_warm_import.log 2>&1 ||
echo "[runner] WARN: warm import nonzero (see /tmp/syn_warm_import.log)"
echo "[runner] warm import: $(( $(date +%s) - warm_t0 ))s"
else
echo "[runner] warm import: skipped (single boot)"
fi

# ------------------------------------------------------------ workers
status_dir="$(mktemp -d /tmp/syn_par.XXXXXX)"
trap 'rm -rf "${status_dir}"' EXIT INT TERM
export status_dir GAME_DIR ROOT_DIR
run_t0=$(date +%s)

run_one() {
t="$1"
FRAME_REL="${t#frame/}"
RES_PATH="res://tests/${t}.gd"
if [ ! -f "${GAME_DIR}/tests/${t}.gd" ] && [ -f "${GAME_DIR}/core/frame/${FRAME_REL}.gd" ]; then
RES_PATH="res://core/frame/${FRAME_REL}.gd"
fi
if [ ! -f "${GAME_DIR}/tests/${t}.gd" ] && [ ! -f "${GAME_DIR}/core/frame/${FRAME_REL}.gd" ]; then
echo "[runner] ?? ${t}: no such test (game/tests/${t}.gd)"
echo "missing" >"${status_dir}/$(printf '%s' "${t}" | tr '/' '_')"
return
fi
# LONG-TIMEOUT SET: the continent shards cost minutes (20 km boots
# ~76 s + streamed faces ~50 s each), and the live boot sim drives three
# horde waves whose inter-wave breaks are SIMULATED seconds: on a loaded
# host the authored 6 s break took 27-38 s of wall clock, and the whole
# test measured 211 s -- 29 s under the default kill, i.e. the gate would
# decide by host speed rather than by the world. Everything else keeps
# 240 s.
PER_TIMEOUT=240
case "${t}" in
probe_stream_continent_a|probe_stream_continent_b|probe_stream_continent_c|probe_stream_continent_d) PER_TIMEOUT=600 ;;
test_full_boot_live) PER_TIMEOUT=600 ;;
# probe_globe_world walks 250 m of real physics on a booted globe. Its own
# budget is FRAMES (dt = 1/60 per physics frame, capped at 4.2x the authored
# walk), so it is wall-clock independent -- but the kill above is wall clock:
# measured 186 s on two cores against a 240 s kill, i.e. the gate would decide
# by host speed. It is already pinned to the serial phase for the same reason.
probe_globe_world) PER_TIMEOUT=600 ;;
esac
slug="$(printf '%s' "${t}" | tr '/' '_')"
# A SLICE prints its own footer from tests/support/slice_harness.gd, so a stage
# that died on a script error still ended with "N/N beats passed" and the helper
# read that as a finished run. A slice drives the real game, so an engine error
# in it is a defect, not a control: its log is read in strict mode.
STRICT_ARGS=""
if [ -f "${GAME_DIR}/tests/${t}.gd" ] && grep -q "slice_harness\.gd" "${GAME_DIR}/tests/${t}.gd" 2>/dev/null; then
STRICT_ARGS="--strict-errors"
fi
t0=$(date +%s)
if (cd "${GAME_DIR}" && timeout "${PER_TIMEOUT}" "${GODOT_BIN}" --headless --path . --script "${RES_PATH}" >"/tmp/syn_${slug}.log" 2>&1); then
dur=$(( $(date +%s) - t0 ))
# A zero exit is not a verdict: the process can exit 0 having run nothing (a
# parse error in the file under test once reported PASS in 7 s). The rule
# lives in ONE place -- scripts/vacuous_check.sh -- and is proven by
# test_vacuous_guard, so the runner, the gate and the shared receipt helper
# cannot drift apart.
if ! vacuous_out=$(sh "${ROOT_DIR}/scripts/vacuous_check.sh" "/tmp/syn_${slug}.log" "${t}" ${STRICT_ARGS} 2>&1); then
echo "[runner]    FAIL ${t} (${dur}s, ${vacuous_out}; log: /tmp/syn_${slug}.log)"
echo "vacuous" >"${status_dir}/${slug}"
else
echo "[runner]    PASS ${t} (${dur}s)"
if [ -n "${TIMINGS_OUT:-}" ]; then
printf '%s\t%s\n' "${t}" "${dur}" >>"${TIMINGS_OUT}"
fi
echo "pass" >"${status_dir}/${slug}"
echo "${t}" >>"${RESUME_APPEND}"
fi
else
echo "[runner]    FAIL ${t} ($(( $(date +%s) - t0 ))s, log: /tmp/syn_${slug}.log)"
grep -E "FAIL|SCRIPT ERROR|Parse Error" "/tmp/syn_${slug}.log" 2>/dev/null | head -3
echo "fail" >"${status_dir}/${slug}"
fi
}
export -f run_one
if [ -n "${timings_out}" ]; then
TIMINGS_OUT="${timings_out}"
export TIMINGS_OUT
: >"${TIMINGS_OUT}"
fi
RESUME_APPEND="${status_dir}/passes"
export RESUME_APPEND

# ------------------------------------------------- phase split
# Timing-sensitive probes run ALONE first (JOBS=1) so CPU contention cannot
# fake a movement regression; the rest run as the swarm.
serial_names=""
par_names=""
for t in ${tests_named}; do
if printf '%s\n' "${SERIAL_SET}" | grep -qx "${t}"; then
serial_names="${serial_names} ${t}"
else
par_names="${par_names} ${t}"
fi
done

if [ -n "${serial_names// /}" ]; then
n_serial=$(printf '%s\n' ${serial_names} | grep -c .)
echo "[runner] serial phase: ${n_serial} timing-sensitive probes, JOBS=1"
printf '%s\n' ${serial_names} | xargs -P 1 -I{} -n1 bash -c 'run_one "$1"' _ {} | cat
fi

if [ -n "${par_names// /}" ]; then
printf '%s\n' ${par_names} | xargs -P "${JOBS}" -I{} -n1 bash -c 'run_one "$1"' _ {} | cat
fi

# ------------------------------------------------------------ tally
pass=0
fail=0
missing=0
failed_names=""
for f in "${status_dir}"/*; do
v="$(cat "${f}")"
case "${v}" in
pass) pass=$((pass + 1)) ;;
missing)
missing=$((missing + 1))
failed_names="${failed_names} $(basename "${f}")"
;;
fail|vacuous)
# A vacuous run is a failure in the totals too: it used to write a status the
# case below did not know, so it counted as neither pass nor fail and a green
# suite could hide it.
fail=$((fail + 1))
failed_names="${failed_names} $(basename "${f}")"
;;
esac
done

if [ -s "${RESUME_APPEND}" ] && [ -n "${resume_file}" ]; then
# Sorted append: idempotent (a re-run name re-passes once).
sort -u "${RESUME_APPEND}" >>"${resume_file}"
fi
rm -rf "${status_dir}"

echo "[runner] ${pass} passed, ${fail} failed${failed_names:+ [${failed_names}]}${missing:+ (${missing} unresolvable names)}"
wall=$(( $(date +%s) - run_t0 ))
echo "[runner] wall time: ${wall}s (${JOBS} jobs)"
if [ "${est_n}" != "0" ] && [ -n "${est_n}" ]; then
echo "[runner] plan est: ${est_n}s, actual: ${wall}s ($(( wall - est_n ))s off)"
fi
if [ -n "${timings_out}" ] && [ -s "${timings_out}" ]; then
{
echo "# Wall seconds per test, measured by --record. --groups balances by these"
echo "# and treats an unknown name as 6 s, so a stale entry is only a hint."
sort -k1,1 "${timings_out}"
} >"${timings_out}.tmp" && mv "${timings_out}.tmp" "${timings_out}"
echo "[runner] timings: $(grep -c . "${timings_out}") lines -> ${timings_out}"
fi
[ "${fail}" -eq 0 ] && [ "${missing}" -eq 0 ]
