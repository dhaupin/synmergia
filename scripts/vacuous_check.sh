#!/bin/sh
# The vacuous-pass verdict -- ONE source for the rule the runner applies and
# the gate that proves it.
#
#   vacuous_check.sh <log> [test-name]   verdict for one finished run
#   vacuous_check.sh --self-test         the rule's own cases
#
# A run that asserted nothing has not passed; it has failed to run. The craft
# round measured the failure mode: a parse error killed `_run` before the first
# check, the process exited 0, and the runner reported PASS in 7 s.
#
# Exit 0 = the run made a verdict (a receipt line, or an exempt observational
# probe). Exit 1 = the run must be reported FAILED.

# Dialects in use: PASS:/FAIL:, PASSED:/FAILED:, [OK], ok=, the --- name:
# ok=true --- footer, and the VACUOUS line itself. Anything else is silence.
# Dialects in use: PASS:/FAIL:, PASSED:/FAILED:, [OK], ok=, the --- name:
	# ok=true --- footer, a positive COUNT footer (--- CRIT SYSTEM: 36 passed,
	# 0 failed --- / icon_paths: 21 passed / --- RESULTS: 1073 compiled ---), and
	# the VACUOUS line itself. A count footer of 0 passed / 0 failed is NOT a
	# receipt -- that is the exact shape of the defect this rule exists for.
	RECEIPT='(^|[^A-Za-z])(PASS|FAIL)(ED)?([^A-Za-z]|$)|\[OK\]|ok=|VACUOUS|[1-9][0-9]* (passed|compiled)'
SCRIPT_ERROR='SCRIPT ERROR|Parse Error'

# Observational probes print measurements and assert no verdict BY DESIGN; a
# human reads their log. Eleven of the fourteen that used to live here now
# assert the invariant they measure (a receipt, non-zero on failure); the three
# left say in their own header what a human still judges. Adding a receipt to
# one is welcome
# -- remove it from this list when you do, and test_vacuous_guard reds if the
# list goes stale.
# this list when you do, and test_vacuous_guard reds if the list goes stale.
EXEMPT="probe_button_touch probe_mouse_emulation probe_real_click"

is_exempt() {
	for e in $EXEMPT; do
		[ "$e" = "$1" ] && return 0
	done
	return 1
}

verdict() {
	log=$1
	name=${2:-}
	if [ ! -f "$log" ]; then
		echo "no log at $log"
		return 1
	fi
	if grep -qE "$RECEIPT" "$log"; then
		# A receipt wins: a negative-control leg may legitimately print
		# SCRIPT ERROR (it is asserting error handling).
		echo "receipt"
		return 0
	fi
	if grep -qE "$SCRIPT_ERROR" "$log"; then
		echo "script error before any check"
		return 1
	fi
	if [ "$name" != "" ] && is_exempt "$name"; then
		echo "exempt observational probe"
		return 0
	fi
	echo "VACUOUS zero checks ran"
	return 1
}

self_test() {
	dir=$(mktemp -d)
	trap 'rm -rf "$dir"' EXIT

	printf 'PASS: a real check\n' > "$dir/pass.log"
	printf 'FAIL: a real failure\n' > "$dir/fail.log"
	printf '[OK] a second dialect\n' > "$dir/ok.log"
	printf 'PASSED: a third dialect\n' > "$dir/passed.log"
	printf -- '--- ACTS SERVICE: ok=true ---\n' > "$dir/dialect.log"
	: > "$dir/silent.log"
	printf 'SCRIPT ERROR: Parse Error: line 4\n' > "$dir/broken.log"
	printf 'SCRIPT ERROR: expected refusal\nPASS: the refusal was named\n' > "$dir/control.log"

	fail=0
	expect() {
		want=$1
		shift
		out=$(verdict "$@" 2>&1)
		got=$?
		if [ "$got" != "$want" ]; then
			echo "SELF-TEST FAIL: want $want got $got ($out) [$*]"
			fail=1
		else
			echo "ok ($out) [$*]"
		fi
	}

	expect 0 "$dir/pass.log" test_anything
	expect 0 "$dir/fail.log" test_anything
	expect 0 "$dir/ok.log" test_anything
	expect 0 "$dir/passed.log" test_anything
	expect 0 "$dir/dialect.log" test_anything
	printf -- '--- CRIT SYSTEM: 36 passed, 0 failed ---\n' > "$dir/count.log"
	printf -- 'icon_paths: 21 passed, 0 failed\n' > "$dir/count2.log"
	printf -- '--- RESULTS: 1073 compiled, 1 baselined, 0 BROKEN ---\n' > "$dir/count3.log"
	printf -- 'vote_surface: 0 passed, 0 failed\n' > "$dir/count_zero.log"
	expect 0 "$dir/count.log" test_anything
	expect 0 "$dir/count2.log" test_anything
	expect 0 "$dir/count3.log" test_anything
	expect 1 "$dir/count_zero.log" test_count_zero
	expect 1 "$dir/silent.log" test_silent
	expect 1 "$dir/broken.log" probe_biodiversity_v7
	expect 0 "$dir/silent.log" probe_real_click
	expect 0 "$dir/control.log" test_anything
	expect 1 "$dir/missing.log" test_anything

	[ "$fail" = "0" ] && echo "SELF-TEST: 10/10"
	return "$fail"
}

case "${1:-}" in
	--self-test) self_test ;;
	"") echo "usage: vacuous_check.sh <log> [test-name] | --self-test" >&2; exit 2 ;;
	*) verdict "$@" ;;
esac
