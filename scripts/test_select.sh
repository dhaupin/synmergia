#!/usr/bin/env bash
# test_select.sh -- which test sets a diff needs.
#
# The default set used to be EVERYTHING: ~13 min locally, ~30 on CI, paid for
# a one-line UI change. This maps the changed paths to the sets that can
# actually see them, so a PR runs smoke + the area it touched.
#
# Usage:
#   scripts/test_select.sh                    # diff vs merge-base with origin/staging
#   scripts/test_select.sh --base HEAD~1      # an explicit base
#   scripts/test_select.sh --files a.gd b.gd  # explicit files (no git)
#   scripts/test_select.sh --explain          # say WHY each set was chosen
#   scripts/test_select.sh --tier fast        # the sets a PUSH pays for
#   scripts/test_select.sh --tier full        # the full matrix (a promote)
#
# Output: one line of set names (smoke always first). Feed it to the runner:
#   sh scripts/godot_test_runner.sh $(scripts/test_select.sh --explain | sed 's/^/--set /')
#
# The law: an UNKNOWN path under game/ selects `all`. Guessing narrow on code
# nobody classified is how a real regression ships untested.
set -u

# Same dash-safe re-exec as the runner: `sh ./scripts/...` is the habit, and
# ${var//pat/} is bash-only.
if [ -z "${BASH_VERSION:-}" ]; then
exec bash "$0" "$@"
fi

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SETS_FILE="${ROOT_DIR}/scripts/testsets.conf"
base=""
explain=0
files=""
tier=""

while [ $# -gt 0 ]; do
	case "$1" in
	--base) base="${2:-}"; shift 2 ;;
	--files) shift; while [ $# -gt 0 ] && [ "${1#--}" = "$1" ]; do files="${files} $1"; shift; done ;;
	--explain) explain=1; shift ;;
	--tier) tier="${2:-}"; shift 2 ;;
	-h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
	*) echo "[select] unknown arg: $1" >&2; exit 2 ;;
	esac
done

if [ -z "${files// /}" ]; then
	if [ -z "${base}" ]; then
		base="$(git -C "${ROOT_DIR}" merge-base HEAD origin/staging 2>/dev/null || echo HEAD~1)"
	fi
	files="$(git -C "${ROOT_DIR}" diff --name-only "${base}"...HEAD 2>/dev/null)"
fi

if [ -z "$(printf '%s' "${files}" | tr -d '[:space:]')" ]; then
	echo "smoke"
	exit 0
fi

# Which sets carry a given test name (a changed test file should run the sets
# that already own it, not just its directory's set).
#
# [untriaged] is NOT an owner: it is the ratchet of names that run in no set, so
# counting it makes "edit one pinned test" select the entire pin list -- 181
# tests that run nowhere on purpose, several of which fail by construction. A
# pinned test therefore contributes no set of its own; it still runs when you
# name it, and the PR's own smoke/area sets still run.
sets_carrying() {
	local name="$1"
	awk -v n="${name}" '
		{ sub(/#.*/, ""); gsub(/^[ \t]+|[ \t]+$/, "") }
		/^\[/ { set = substr($0, 2, length($0) - 2); next }
		$0 == n && set != "" && set != "untriaged" { print set }
	' "${SETS_FILE}"
}

classify() {
	local p="$1" base_name rel carried
	case "${p}" in
	# --- a changed TEST runs the sets that already carry it
	game/tests/*.gd)
		base_name="$(basename "${p}" .gd)"
		sets_carrying "${base_name}" | tr '\n' ' '
		return ;;
	# A frame file is TWO kinds under one directory: a co-located test, which
	# testsets.conf registers by its path under game/core/frame (`math/test_nsc9`,
	# not `test_nsc9`), and a PRIMITIVE like `math/nsc9.gd`, which is not a test
	# at all and belongs to the frame area. The single arm that covered both used
	# to swallow the primitive (bare-name lookup found nothing) and shadow the
	# area arm below, so editing a frame primitive selected `smoke` and nothing
	# else -- a real regression in the one place the frame is tested.
	game/core/frame/*/*.gd)
		rel="${p#game/core/frame/}"; rel="${rel%.gd}"
		carried="$({ sets_carrying "${rel}"; sets_carrying "$(basename "${p}" .gd)"; } | tr '\n' ' ')"
		if [ -n "${carried// /}" ]; then echo "${carried}"; else echo "frame net"; fi
		return ;;
	# --- engine-wide surfaces: nothing narrows these
	game/project.godot|game/core/autoload/*|game/core/schemas/*|game/core/services/*|\
	game/core/entities/*|game/core/components/*|game/core/events/*|\
	scripts/godot_test_runner.sh|scripts/testsets.conf)
		echo "all"; return ;;
	# --- areas
	game/core/frame/*|game/adapters/*) echo "frame net"; return ;;
	game/ui/*) echo "ui"; return ;;
	game/scenes/worlds/*|game/core/world/*|game/data/biomes/*|game/data/props/*|game/data/flora/*|\
	game/data/models/*|game/data/clipmaps/*|game/data/worlds/*|game/shaders/*|\
	game/core/terrain/*|game/entities/terrain*)
		echo "world"; return ;;
	game/data/skills/*|game/data/items/*|game/data/effects/*|game/core/combat/*)
		echo "combat"; return ;;
	game/data/quests/*|game/data/npcs/*|game/data/dialogs/*|game/data/acts/*|\
	game/data/signs/*|game/data/titles/*|game/data/achievements/*|game/data/audio/*)
		echo "data"; return ;;
	game/connectors/*|game/core/agent*|game/web*)
		echo "agent"; return ;;
	game/data/*) echo "data economy"; return ;;
	game/srv/*) echo "net"; return ;;
	# --- docs, labs, CI: the smoke gate is the whole risk
	labs/*|*.md|.github/*|packs/*|web/*) return ;;
	# --- anything else under game/: be conservative
	game/*) echo "all"; return ;;
	*) return ;;
	esac
}

picked="smoke"
for f in ${files}; do
	got="$(classify "${f}")"
	[ "${explain}" = "1" ] && [ -n "${got}" ] && echo "[select] ${f} -> ${got}" >&2
	picked="${picked} ${got}"
done

# Dedupe, order preserved, smoke first.
picked="$(printf '%s\n' ${picked} | awk 'NF && !seen[$0]++' | tr '\n' ' ' | sed 's/ *$//')"

# THE TIER SPLIT. A push pays the fast sets; the full matrix runs only on a
# promote (a PR into main, a push to main), on a PR labelled `full-ci`, or on a
# dispatch that names its sets. The map is scripts/testtiers.conf and the one
# reader is scripts/test_tier.sh, so this file keeps no second copy.
case "${tier}" in
"") ;;
full) picked="all" ;;
fast) picked="$(sh "${ROOT_DIR}/scripts/test_tier.sh" filter fast ${picked})" ;;
*) echo "[select] unknown --tier '${tier}' (fast | full)" >&2; exit 2 ;;
esac
printf '%s\n' "${picked}"
