#!/bin/sh
# The vacuous-pass verdict -- ONE source for the rule the runner applies and
# the gate that proves it.
##   vacuous_check.sh <log> [test-name] [--strict-errors]
#                                        verdict for one finished run
#   vacuous_check.sh --self-test         the rule's own cases
#
# A SLICE (a test that extends tests/support/slice_harness.gd) prints its own
# footer at finish, so a crash in the middle of a stage looked exactly like a
# finished run: receipt, then the footer, then exit 0. The runner reads a
# slice's log with --strict-errors, where an engine error anywhere fails the
# run. A test that ASSERTS error handling keeps the default mode.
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
# A CRASH is the engine refusing to finish the statement it was in. It is the
# shape of the worst bug this rule exists for: a lane's run hit "Invalid type
# in function '_surface_scripts' ... previously freed", printed one PASS before
# dying, exited 0, and the runner reported PASS.
CRASH='SCRIPT ERROR|Parse Error|previously freed'
# A FOOTER is how a finished run says it is done ("--- NAME: 3 passed, 0 failed
# ---", "=== VACUOUS GUARD: 14 passed, 0 failed ==="). Engine teardown noise
# after a footer is a different thing from a run that never got to its footer.
TERMINAL='^--- .* ---$|^=== .* ===$'

# Observational probes print measurements and assert no verdict BY DESIGN; a
# human reads their log. Eleven of the fourteen that used to live here now
# assert the invariant they measure (a receipt, non-zero on failure); the three
# left say in their own header what a human still judges. Adding a receipt to
# one is welcome
# -- remove it from this list when you do, and test_vacuous_guard reds if the
# list goes stale.
# this list when you do, and test_vacuous_guard reds if the list goes stale.
EXEMPT="probe_button_touch probe_mouse_emulation probe_real_click probe_enemy_orientation"

is_exempt() {
	for e in $EXEMPT; do
		[ "$e" = "$1" ] && return 0
	done
	return 1
}

verdict() {
	log=$1
	name=${2:-}
	mode=${3:-}
	if [ ! -f "$log" ]; then
		echo "no log at $log"
		return 1
	fi
	# STRICT MODE (a slice): an engine error is a defect, not a control, and
	# the slice's own footer cannot outvote it.
	if [ "$mode" = "--strict-errors" ]; then
		strict_line=$(grep -nE "$CRASH" "$log" | head -1 | cut -d: -f1)
		if [ -n "$strict_line" ]; then
			echo "a script error inside the run (line $strict_line; a slice's footer cannot outvote it)"
			return 1
		fi
	fi
	if grep -qE "$RECEIPT" "$log"; then
		# A receipt wins over an EARLIER error: a negative-control leg may
		# legitimately print SCRIPT ERROR (it is asserting error handling), and
		# then assert afterwards. What a receipt must not survive is an error
		# that lands after the last verdict when the run never reached a footer:
		# that run died in the middle of its body and the receipt is from a leg
		# that ran before the crash.
		last_rec=$(grep -nE "$RECEIPT" "$log" | tail -1 | cut -d: -f1)
		last_crash=$(grep -nE "$CRASH" "$log" | tail -1 | cut -d: -f1)
		if [ -n "$last_rec" ] && [ -n "$last_crash" ] && [ "$last_crash" -gt "$last_rec" ]; then
			if ! grep -qE "$TERMINAL" "$log"; then
				echo "died after its last verdict (script error at line $last_crash, no footer)"
				return 1
			fi
		fi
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
	ok=0
	total=0
	expect() {
		want=$1
		shift
		out=$(verdict "$@" 2>&1)
		got=$?
		total=$((total + 1))
		if [ "$got" != "$want" ]; then
			echo "SELF-TEST FAIL: want $want got $got ($out) [$*]"
			fail=1
		else
			ok=$((ok + 1))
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

	# THE CRASH LEGS: a receipt followed by a crash with no footer is a run
	# that died mid-body (one PASS printed, then the statement aborted, then
	# exit 0). The same crash AFTER a footer is a finished run plus engine
	# teardown, and a crash BEFORE the receipt is a negative-control leg.
	printf 'PASS: the only leg that ran\nSCRIPT ERROR: Invalid type in function _x ... previously freed\n' > "$dir/crash_no_footer.log"
	printf 'PASS: a leg\n--- THING: 3 passed, 0 failed ---\nSCRIPT ERROR: teardown noise after the footer\n' > "$dir/crash_after_footer.log"
	printf 'PASS: a leg\nSCRIPT ERROR: later noise\n--- THING: 3 passed, 0 failed ---\n' > "$dir/crash_before_footer.log"
	expect 1 "$dir/crash_no_footer.log" test_crashed_mid_run
	expect 0 "$dir/crash_after_footer.log" test_finished_then_teardown
	expect 0 "$dir/crash_before_footer.log" test_asserted_then_finished

	# THE SLICE LEGS: a slice prints its own footer from the harness, so a stage
	# that died on a script error still ends with "N/N beats passed". Strict mode
	# is what the runner applies to a slice; default mode stays for a test that
	# asserts error handling.
	printf 'PASS: a leg\nSCRIPT ERROR: Invalid call. Nonexistent function _x\n=== PLAYTHROUGH: 12/12 beats passed ===\n' > "$dir/slice_crash.log"
	printf 'PASS: a leg\n=== PLAYTHROUGH: 12/12 beats passed ===\n' > "$dir/slice_clean.log"
	expect 0 "$dir/slice_crash.log" play_vertical_slice
	expect 1 "$dir/slice_crash.log" play_vertical_slice --strict-errors
	expect 0 "$dir/slice_clean.log" play_vertical_slice --strict-errors
	expect 1 "$dir/control.log" test_anything --strict-errors

	[ "$fail" = "0" ] && echo "SELF-TEST: $ok/$total"
	return "$fail"
}

case "${1:-}" in
	--self-test) self_test ;;
	"") echo "usage: vacuous_check.sh <log> [test-name] | --self-test" >&2; exit 2 ;;
	*) verdict "$@" ;;
esac
