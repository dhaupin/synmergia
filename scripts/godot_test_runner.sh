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
# --groups N prints a JSON matrix plan (N groups, longest-first when a cost
# table exists) for CI.
# --lint-sets is the coverage gate: every runnable test on disk must be in a
# set or pinned in [untriaged], and every name a set declares must resolve.
#
# It runs them CONCURRENTLY, so there is ONE runner to remember, not two:
#   * one test, or JOBS=1 -> a single boot, no warm-import tax
#   * many tests          -> the .godot import is warmed ONCE, single-
#     threaded (a cold cache hit by N importers at once is the "abort only
#     under concurrent load" boot-noise class), then the boots run
#     JOBS-at-a-time.
#
# Usage:
#   sh ./scripts/godot_test_runner.sh                          # smoke set
#   sh ./scripts/godot_test_runner.sh --set world --set smoke   # terrain work
#   sh ./scripts/godot_test_runner.sh --list-sets               # what exists
#   sh ./scripts/godot_test_runner.sh --set ui --dry-run        # resolve only
#   sh ./scripts/godot_test_runner.sh --lint-sets               # coverage gate
#   sh ./scripts/godot_test_runner.sh --groups 4 --set all      # matrix plan
#   sh ./scripts/godot_test_runner.sh --count --set all         # how many tests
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
# JOBS is BOTH the documented env knob and the -j value. It used to be the
# -j value only, so the lane rule in AGENTS.md ("JOBS=2 sh ... --set <area>")
# ran the 4-wide default and the box got twice the boots the lane asked for.
JOBS="${JOBS:-4}"
# Wall-clock origin for the final `[runner] wall: Ns` line (R7 timing gate).
RUNNER_T0=$(date +%s)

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
count_only=0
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
--count)
# Plan only: print the number of tests a selection resolves to and exit. CI
# sizes its matrix from this instead of guessing, so an area set that grows
# past the per-group budget fans out on its own.
count_only=1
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
--groups)
# Plan only: split the selection into N groups (longest-first by cost when
# scripts/testcosts.conf exists, else round-robin) and print a JSON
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
# MEMORY CAP: a worker is a full godot boot. The light boots measure ~267 MiB
# but the playthroughs (play_vertical_slice, the world/room slices) measure
# 1901 MiB peak, so 1536 was UNDER the real cost: on a 4-core/16 GiB box the
# width cap (2x cores = 8) let a bare `--set all` ask for 8 x 1901 MiB = 14.9
# GiB on a box with no swap, and the orchestrator reports the OOM as a dead
# sandbox with nothing in its own log. The per-worker figure is now the
# measured peak plus headroom, and the width leaves MEM_RESERVE_MB for the
# agent server and the page cache.
MEM_PER_JOB_MB="${MEM_PER_JOB_MB:-2048}"
MEM_RESERVE_MB="${MEM_RESERVE_MB:-3072}"
MEM_AVAIL_MB=$(awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo 2>/dev/null || echo 0)
if [ "${MEM_AVAIL_MB}" -gt 0 ]; then
MEM_MAX=$(( (MEM_AVAIL_MB - MEM_RESERVE_MB) / MEM_PER_JOB_MB ))
[ "${MEM_MAX}" -lt 1 ] && MEM_MAX=1
if [ "${JOBS}" -gt "${MEM_MAX}" ]; then
echo "[runner] JOBS ${JOBS} > RAM budget (${MEM_MAX} x ${MEM_PER_JOB_MB} MiB + ${MEM_RESERVE_MB} MiB reserve of ${MEM_AVAIL_MB} MiB), capped"
JOBS="${MEM_MAX}"
fi
fi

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

if [ "${count_only}" = "1" ]; then
printf '%s\n' "${tests_named}" | awk 'NF { n++ } END { print n + 0 }'
exit 0
fi

if [ "${groups_n}" -gt 0 ]; then
# Longest-first when a cost table exists (scripts/testcosts.conf): a group's
# wall is its slowest schedule, so dealing by COUNT pays for the worst deal --
# eight groups of 50 measured 96 s to 208 s on one run. With no table the
# weights are all 1.0 and this is exactly the round-robin it replaced.
if command -v python3 >/dev/null 2>&1; then
costs_file="${ROOT_DIR}/scripts/testcosts.conf"
packed="$(python3 "${ROOT_DIR}/scripts/test_costs.py" pack --n "${groups_n}" --costs "${costs_file}" \
--tests "$(printf '%s' "${tests_named}" | tr '\n' ' ')" 2>/dev/null)" || packed=""
if [ -n "${packed}" ]; then
printf '%s\n' "${packed}"
exit 0
fi
fi
printf '%s\n' "${tests_named}" | awk -v N="${groups_n}" '
NF { n++; t[n] = $0 }
END {
if (n == 0) { print "[]"; exit }
if (N > n) N = n
for (i = 1; i <= n; i++) g[i] = ((i - 1) % N) + 1
json = "["
for (k = 1; k <= N; k++) {
s = ""
for (i = 1; i <= n; i++) if (g[i] == k) s = s (s == "" ? "" : " ") t[i]
if (s != "") json = json "{\"name\":\"g" k "\",\"tests\":\"" s "\"},"
}
sub(/,$/, "", json)
print json "]"
}'
exit 0
fi
# ------------------------------------------------------- set coverage lint
# A runnable test is a SceneTree script: `extends SceneTree` or a slice
# (`tests/support/slice_harness.gd`).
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
grep -qE 'extends SceneTree|slice_harness\.gd' "${f}" 2>/dev/null || continue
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
# (3) the cap above is PER FILE, and a sweep leaves one file per test, so the
# aggregate is what fills a disk: 858 names x up to 256 MiB is unbounded.
# Keep the whole syn_* set under LOG_BUDGET_MB by dropping the oldest first.
LOG_BUDGET_MB="${LOG_BUDGET_MB:-512}"
LOG_BUDGET_B=$((LOG_BUDGET_MB * 1048576))
LOG_TOTAL_B=$(du -cb /tmp/syn_*.log 2>/dev/null | tail -1 | awk '{print $1 + 0}')
if [ "${LOG_TOTAL_B:-0}" -gt "${LOG_BUDGET_B}" ]; then
echo "[runner] /tmp/syn_* logs hold $((LOG_TOTAL_B / 1048576)) MiB (budget ${LOG_BUDGET_MB} MiB); dropping the oldest"
for f in $(ls -1tr /tmp/syn_*.log 2>/dev/null); do
[ "${LOG_TOTAL_B}" -le "${LOG_BUDGET_B}" ] && break
sz=$(stat -c %s "$f" 2>/dev/null || echo 0)
rm -f "$f"
LOG_TOTAL_B=$((LOG_TOTAL_B - sz))
done
fi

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
#
# FRESHNESS (R7 CI velocity): the import costs ~9-10 s even on a warm .godot
# cache, and it was paid AGAIN right after CI's own import step (and on every
# local batch that changed no source). A completed import now leaves a stamp
# in game/.godot/syn_import_stamp; when the stamp exists, the class cache
# exists and NO import-relevant source under game/ (excluding game/.godot)
# is newer than the stamp, the cache already covers this tree and the warm
# boot is skipped. A missing/stale stamp runs the import exactly as before and
# re-stamps on success. The last measured warm seconds live beside the stamp
# so the skip line can report what it saved.
IMPORT_STAMP="${GAME_DIR}/.godot/syn_import_stamp"
IMPORT_LAST="${GAME_DIR}/.godot/syn_import_seconds"
import_is_fresh() {
	[ -f "${IMPORT_STAMP}" ] || return 1
	[ -f "${GAME_DIR}/.godot/global_script_class_cache.cfg" ] || return 1
	local newer
	newer="$(find "${GAME_DIR}" -path "${GAME_DIR}/.godot" -prune -o -type f \( \
		-name '*.gd' -o -name '*.tres' -o -name '*.tscn' -o -name '*.import' \
		-o -name '*.gdshader' -o -name '*.glb' -o -name '*.gltf' -o -name '*.png' \
		-o -name '*.webp' -o -name '*.jpg' -o -name '*.svg' -o -name '*.wav' \
		-o -name '*.ogg' -o -name '*.mp3' -o -name '*.json' -o -name '*.cfg' \
		-o -name 'project.godot' \) -newer "${IMPORT_STAMP}" -print -quit 2>/dev/null)"
	[ -z "${newer}" ]
}
need_warm=0
if [ "${JOBS}" -gt 1 ] && [ "${n_tests}" -gt 1 ]; then
need_warm=1
fi
if [ "${SKIP_WARM:-0}" = "1" ]; then
echo "[runner] warm import: skipped (SKIP_WARM=1)"
elif [ "${need_warm}" = "1" ]; then
if import_is_fresh; then
saved="?"
if [ -f "${IMPORT_LAST}" ]; then saved="$(cat "${IMPORT_LAST}" 2>/dev/null)"; fi
echo "[runner] warm import: skipped (cache fresh, stamp covers the tree; last warm ${saved}s)"
else
warm_t0=$(date +%s)
if "${GODOT_BIN}" --headless --path "${GAME_DIR}" --import >/tmp/syn_warm_import.log 2>&1; then
touch "${IMPORT_STAMP}"
else
echo "[runner] WARN: warm import nonzero (see /tmp/syn_warm_import.log)"
fi
warm_s=$(( $(date +%s) - warm_t0 ))
echo "${warm_s}" >"${IMPORT_LAST}" 2>/dev/null || true
echo "[runner] warm import: ${warm_s}s"
fi
else
echo "[runner] warm import: skipped (single boot)"
fi

# ------------------------------------------------------------ workers
status_dir="$(mktemp -d /tmp/syn_par.XXXXXX)"
trap 'rm -rf "${status_dir}"' EXIT INT TERM
export status_dir GAME_DIR ROOT_DIR

run_one() {
t="$1"
FRAME_REL="${t#frame/}"
RES_PATH="res://tests/${t}.gd"
test_t0="$(date +%s)"
if [ ! -f "${GAME_DIR}/tests/${t}.gd" ] && [ -f "${GAME_DIR}/core/frame/${FRAME_REL}.gd" ]; then
RES_PATH="res://core/frame/${FRAME_REL}.gd"
fi
if [ ! -f "${GAME_DIR}/tests/${t}.gd" ] && [ ! -f "${GAME_DIR}/core/frame/${FRAME_REL}.gd" ]; then
echo "[runner] ?? ${t}: no such test (game/tests/${t}.gd)"
echo "missing" >"${status_dir}/$(printf '%s' "${t}" | tr '/' '_')"
return
fi
PER_TIMEOUT=240
slug="$(printf '%s' "${t}" | tr '/' '_')"
# A SLICE prints its own footer from tests/support/slice_harness.gd, so a stage
# that died on a script error still ended with "N/N beats passed" and the helper
# read that as a finished run. A slice drives the real game, so an engine error
# in it is a defect, not a control: its log is read in strict mode.
STRICT_ARGS=""
if [ -f "${GAME_DIR}/tests/${t}.gd" ] && grep -q "slice_harness\.gd" "${GAME_DIR}/tests/${t}.gd" 2>/dev/null; then
STRICT_ARGS="--strict-errors"
fi
if (cd "${GAME_DIR}" && timeout "${PER_TIMEOUT}" "${GODOT_BIN}" --headless --path . --script "${RES_PATH}" >"/tmp/syn_${slug}.log" 2>&1); then
# A zero exit is not a verdict: the process can exit 0 having run nothing (a
# parse error in the file under test once reported PASS in 7 s). The rule
# lives in ONE place -- scripts/vacuous_check.sh -- and is proven by
# test_vacuous_guard, so the runner, the gate and the shared receipt helper
# cannot drift apart.
if ! vacuous_out=$(sh "${ROOT_DIR}/scripts/vacuous_check.sh" "/tmp/syn_${slug}.log" "${t}" ${STRICT_ARGS} 2>&1); then
echo "[runner]    FAIL ${t} (${vacuous_out}; log: /tmp/syn_${slug}.log)"
echo "vacuous" >"${status_dir}/${slug}"
else
echo "[runner]    PASS ${t} $(( $(date +%s) - test_t0 ))s"
echo "pass" >"${status_dir}/${slug}"
echo "${t}" >>"${RESUME_APPEND}"
fi
else
echo "[runner]    FAIL ${t} ($(( $(date +%s) - test_t0 ))s; log: /tmp/syn_${slug}.log)"
grep -E "FAIL|SCRIPT ERROR|Parse Error" "/tmp/syn_${slug}.log" 2>/dev/null | head -3
echo "fail" >"${status_dir}/${slug}"
fi
}
export -f run_one
RESUME_APPEND="${status_dir}/passes"
export RESUME_APPEND

if [ -n "${tests_named// /}" ]; then
printf '%s
' ${tests_named} | xargs -P "${JOBS}" -I{} -n1 bash -c 'run_one "$1"' _ {} | cat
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

echo "[runner] wall: $(( $(date +%s) - RUNNER_T0 ))s"
echo "[runner] ${pass} passed, ${fail} failed${failed_names:+ [${failed_names}]}${missing:+ (${missing} unresolvable names)}"
[ "${fail}" -eq 0 ] && [ "${missing}" -eq 0 ]
