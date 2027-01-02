#!/bin/sh
# test_tier.sh -- the ONE reader of scripts/testtiers.conf.
#
# A push pays the FAST sets; a promote (or the `full-ci` label) pays the FULL
# matrix. This script answers three questions and owns nothing else:
#
#   sh scripts/test_tier.sh list fast                    # the fast sets
#   sh scripts/test_tier.sh filter fast smoke world ui    # keep the fast ones
#   sh scripts/test_tier.sh --lint                       # every set classified
#
# `filter` treats `all` / `all-heavy` (the VIEW sets) as "the whole tier", so a
# diff the selector could not narrow still runs a bounded gate instead of every
# test in the tree. An empty answer is `smoke`: a gate with nothing to run is
# not a gate.
#
# `--lint` fails when a set in testsets.conf is in neither tier or in both, and
# when a tier names a set that does not exist. It is plan-only (no Godot) and
# runs in the plan job, so a new set cannot be silently free.

set -u

# Same dash-safe re-exec as the runner and the selector: `sh ./scripts/...` is
# the habit, and ${var//pat/} is bash-only.
if [ -z "${BASH_VERSION:-}" ]; then
exec bash "$0" "$@"
fi

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SETS_FILE="${ROOT_DIR}/scripts/testsets.conf"
TIERS_FILE="${ROOT_DIR}/scripts/testtiers.conf"

# Sets that are views over the others, not sets a diff selects.
VIEW_SETS="all all-heavy untriaged"

die() {
	echo "[tier] $*" >&2
	exit 2
}

[ -f "${TIERS_FILE}" ] || die "missing ${TIERS_FILE}"

tier_members() {
	awk -v want="[$1]" '
		{ sub(/#.*/, ""); gsub(/^[ \t]+|[ \t]+$/, "") }
		$0 == "" { next }
		$0 == want { inb = 1; next }
		/^\[/ { inb = 0 }
		inb { print }
	' "${TIERS_FILE}"
}

tier_known() {
	grep -qx "\[$1\]" "${TIERS_FILE}"
}

lint() {
	rc=0
	# Every real set is classified exactly once.
	for s in $(grep -oE "^\[[^]]+\]" "${SETS_FILE}" | tr -d '[]'); do
		case " ${VIEW_SETS} " in
		*" ${s} "*) continue ;;
		esac
		n=$(awk -v n="${s}" '
			{ sub(/#.*/, ""); gsub(/^[ \t]+|[ \t]+$/, "") }
			/^\[/ { tier = substr($0, 2, length($0) - 2); next }
			$0 == n { print tier }
		' "${TIERS_FILE}" | tr '\n' ' ' | sed 's/ *$//')
		words=$(printf '%s\n' ${n} | grep -c . || true)
		case "${words}" in
		0) echo "[tier] UNFILED  ${s}  (no tier: a push would never pay for it)" >&2; rc=1 ;;
		1) ;;
		*) echo "[tier] TWICE    ${s}  (tiers: ${n})" >&2; rc=1 ;;
		esac
	done
	# Every tier names a set that exists.
	for t in $(grep -oE "^\[[^]]+\]" "${TIERS_FILE}" | tr -d '[]'); do
		for s in $(tier_members "${t}"); do
			if ! grep -qx "\[${s}\]" "${SETS_FILE}"; then
				echo "[tier] MISSING  ${s}  (tier ${t} names no such set)" >&2
				rc=1
			fi
			case " ${VIEW_SETS} " in
			*" ${s} "*) echo "[tier] VIEW     ${s}  (a view set cannot be a tier member)" >&2; rc=1 ;;
			esac
		done
	done
	if [ "${rc}" = "0" ]; then
		echo "[tier] PASS -- every set is filed in one tier ($(grep -cE '^[a-z]' "${TIERS_FILE}") sets, $(grep -oE '^\[[^]]+\]' "${TIERS_FILE}" | tr -d '[]' | tr '\n' ' '))"
	fi
	return "${rc}"
}

cmd="${1:-}"
case "${cmd}" in
--lint)
	lint
	exit $?
	;;
list)
	tier_known "${2:-}" || die "unknown tier '${2:-}' (have: $(grep -oE '^\[[^]]+\]' "${TIERS_FILE}" | tr -d '[]' | tr '\n' ' '))"
	tier_members "$2"
	;;
filter)
	tier="${2:-}"
	shift 2 2>/dev/null || true
	tier_known "${tier}" || die "unknown tier '${tier}' (have: $(grep -oE '^\[[^]]+\]' "${TIERS_FILE}" | tr -d '[]' | tr '\n' ' '))"
	members=" $(tier_members "${tier}" | tr '\n' ' ') "
	out=""
	dropped=""
	for s in "$@"; do
		case "${s}" in
		all | all-heavy)
			for m in ${members}; do out="${out} ${m}"; done
			continue
			;;
		esac
		case "${members}" in
		*" ${s} "*) out="${out} ${s}" ;;
		*) dropped="${dropped} ${s}" ;;
		esac
	done
	if [ -n "${dropped// /}" ]; then
		echo "[tier] full-only, deferred to the promote (or the full-ci label):${dropped}" >&2
	fi
	out="$(printf '%s\n' ${out} | awk 'NF && !seen[$0]++' | tr '\n' ' ' | sed 's/ *$//')"
	# smoke first: it is the gate every change pays.
	out="$(printf '%s\n' ${out} | awk '{ if ($0 == "smoke") s = 1; else a[++n] = $0 } END { if (s) printf "smoke "; for (i = 1; i <= n; i++) printf "%s ", a[i] }' | sed 's/ *$//')"
	[ -z "${out}" ] && out="smoke"
	printf '%s\n' "${out}"
	;;
"" | -h | --help)
	sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
	;;
*)
	die "unknown command '${cmd}' (list | filter | --lint)"
	;;
esac
