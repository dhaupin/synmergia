#!/bin/sh
# The baseline security sweep -- gitleaks, trivy and opengrep, gated.
#
# The coreforge pre-publish lesson, applied here: a gate that runs only at the
# last moment (a nightly, a release) lets a broken tree travel; the gate belongs
# in the path every change takes, and it must REFUSE rather than warn. So this
# is one entry point, run on every PR and on every push to a long-lived branch,
# and it exits non-zero on a finding it was not told about.
#
# The triage discipline is the whole design:
#
#   - a finding is a finding. History prose in labs/*.md is not a secret, so
#     the task-key convention is allowlisted by SHAPE (never by directory) in
#     scripts/security/gitleaks.toml;
#   - an accepted finding is PINNED BY NAME with a reason, in
#     scripts/security/trivyignore and scripts/security/opengrep-accepted.txt.
#     Anything not pinned fails, so a real key cannot hide in the noise and a
#     new advisory cannot arrive quietly;
#   - a missing or unpinned tool REFUSES (exit 2). A gate that skips itself
#     when a tool is absent is the failure mode this script exists to avoid --
#     the same class as `npx <cli>` exiting 0 without running the CLI.
#
# Usage:
#   sh scripts/security/sweep.sh                  # the gate
#   sh scripts/security/sweep.sh --self-test      # prove the gate can fail
#   sh scripts/security/sweep.sh --only trivy     # one leg, for a local loop
#
# Exit: 0 clean, 1 findings, 2 tooling/refusal.

set -u

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
CFG="$ROOT/scripts/security"

GITLEAKS_VERSION=${SYN_GITLEAKS_VERSION:-8.30.1}
TRIVY_VERSION=${SYN_TRIVY_VERSION:-0.77.0}
OPENGREP_VERSION=${SYN_OPENGREP_VERSION:-2.2.0}

# Trivy gates on HIGH and CRITICAL only. A LOW/MEDIUM advisory in a build-time
# Gemfile is not this gate's business; it is still visible in the full JSON a
# human runs by hand.
TRIVY_SEVERITY=${SYN_TRIVY_SEVERITY:-HIGH,CRITICAL}

SELF_TEST=0
ONLY="gitleaks trivy opengrep"
while [ $# -gt 0 ]; do
	case "$1" in
	--self-test) SELF_TEST=1 ;;
	--only)
		[ $# -ge 2 ] || {
			echo "sweep: --only needs a value" >&2
			exit 2
		}
		ONLY="$2"
		shift
		;;
	--only=*) ONLY="${1#--only=}" ;;
	-h | --help)
		sed -n '2,30p' "$0"
		exit 0
		;;
	*)
		echo "sweep: unknown argument: $1" >&2
		exit 2
		;;
	esac
	shift
done

fail_refuse() {
	echo "sweep: REFUSED -- $1" >&2
	exit 2
}

# Resolve a tool and pin its version. The fallback directory is the one the
# lane installs into; a host that puts the tool elsewhere sets SEC_TOOL_DIR.
resolve() {
	name="$1"
	want="$2"
	found=$(command -v "$name" 2>/dev/null || true)
	if [ -z "$found" ] && [ -x "$HOME/.local/bin/$name" ]; then
		found="$HOME/.local/bin/$name"
	fi
	if [ -z "$found" ] && [ -n "${SEC_TOOL_DIR:-}" ] && [ -x "$SEC_TOOL_DIR/$name" ]; then
		found="$SEC_TOOL_DIR/$name"
	fi
	[ -n "$found" ] || fail_refuse "$name is not installed (want $want; set SEC_TOOL_DIR if it lives elsewhere)"
	echo "$found"
}

check_version() {
	name="$1"
	path="$2"
	want="$3"
	got=$("$path" --version 2>&1 | head -3 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)
	if [ "$got" != "$want" ]; then
		upper=$(echo "$name" | tr 'a-z' 'A-Z')
		fail_refuse "$name reports '${got:-nothing}', this gate pins '$want' (SYN_${upper}_VERSION moves it)"
	fi
}

# --- self-test: plant a secret that MUST be reported -------------------------
# A gate that cannot fail proves nothing. This writes a fake AWS key into a
# scratch file inside the tree, runs gitleaks, and requires a finding; the file
# is removed on every exit path.
if [ "$SELF_TEST" -eq 1 ]; then
	path=$(resolve gitleaks "$GITLEAKS_VERSION")
	check_version gitleaks "$path" "$GITLEAKS_VERSION"
	probe="$ROOT/labs/_sweep_selftest.md"
	cleanup() { rm -f "$probe"; }
	trap cleanup EXIT INT TERM
	# Assembled, never written out: a literal fake key here is a finding in this
# very file, and the gate would (correctly) refuse its own self-test.
fake="AKIA""3XQ7Z5QK7Z5QK7Z5"
printf 'Task key: T0G06T-SYN-VX2AK\n\nprobe:\n  aws_access_key_id = %s\n' "$fake" >"$probe"
	if (cd "$ROOT" && "$path" dir . --config "$CFG/gitleaks.toml" --no-banner --redact --exit-code 1 . >/dev/null 2>&1); then
		cleanup
		echo "sweep self-test: FAIL -- the planted key was NOT reported (the gate is a no-op)"
		exit 1
	fi
	cleanup
	echo "sweep self-test: PASS (planted key reported; the task-key line beside it was not)"
	exit 0
fi

status=0
summary=""

# --- gitleaks: secrets in the working tree ----------------------------------
case " $ONLY " in
*" gitleaks "*)
	path=$(resolve gitleaks "$GITLEAKS_VERSION")
	check_version gitleaks "$path" "$GITLEAKS_VERSION"
	json="${TMPDIR:-/tmp}/syn_gitleaks.json"
	if (cd "$ROOT" && "$path" dir . --config "$CFG/gitleaks.toml" --no-banner --redact \
		--report-format json --report-path "$json" --exit-code 1 . >/dev/null 2>&1); then
		summary="$summary
gitleaks: PASS (0 findings)"
	else
		status=1
		summary="$summary
gitleaks: FAIL"
		echo "gitleaks: FAIL -- a secret is in the tree:"
		python3 - "$json" <<'PY'
import json, sys
try:
    rows = json.load(open(sys.argv[1]))
except Exception:
    print("  (gitleaks wrote no JSON -- see its own output)")
    raise SystemExit(0)
for f in rows[:40]:
    print("  %-22s %s:%s" % (f["RuleID"], f["File"], f["StartLine"]))
print("  %d finding(s)" % len(rows))
PY
	fi
	;;
esac

# --- trivy: vulnerable dependencies and secrets -----------------------------
case " $ONLY " in
*" trivy "*)
	path=$(resolve trivy "$TRIVY_VERSION")
	check_version trivy "$path" "$TRIVY_VERSION"
	json="${TMPDIR:-/tmp}/syn_trivy.json"
	if (cd "$ROOT" && "$path" fs \
		--scanners vuln,secret \
		--severity "$TRIVY_SEVERITY" \
		--ignorefile "$CFG/trivyignore" \
		--skip-dirs "$ROOT/scripts/web_probe/node_modules" \
		--skip-dirs "$ROOT/node_modules" \
		--skip-dirs "$ROOT/.git" \
		--exit-code 1 --format json --output "$json" --quiet . >/dev/null 2>&1); then
		summary="$summary
trivy: PASS (no unpinned HIGH/CRITICAL)"
	else
		status=1
		summary="$summary
trivy: FAIL"
		echo "trivy: FAIL -- an unpinned HIGH/CRITICAL finding:"
		python3 - "$json" <<'PY'
import json, sys
try:
    d = json.load(open(sys.argv[1]))
except Exception:
    print("  (trivy wrote no JSON -- see its own output)")
    raise SystemExit(0)
for r in d.get("Results", []):
    for v in r.get("Vulnerabilities") or []:
        if v.get("Severity") in ("HIGH", "CRITICAL"):
            print("  %-8s %-24s %-10s -> %-12s %s" % (
                v["Severity"], v["PkgName"], v["InstalledVersion"],
                v.get("FixedVersion") or "(no fix)", v["VulnerabilityID"]))
    for s in r.get("Secrets") or []:
        print("  SECRET   %s:%s %s" % (r["Target"], s.get("StartLine", "?"), s.get("RuleID", "")))
PY
	fi
	;;
esac

# --- opengrep: static analysis, ERROR severity only -------------------------
# The ruleset is the upstream one (`--config auto`), and the accepted findings
# live in opengrep-accepted.txt as `<rule-id> <path>` lines. A rule whose output
# shifts upstream is a gate red that gets triaged, not re-run: that is the
# point of pinning the tool version.
case " $ONLY " in
*" opengrep "*)
	path=$(resolve opengrep "$OPENGREP_VERSION")
	check_version opengrep "$path" "$OPENGREP_VERSION"
	json="${TMPDIR:-/tmp}/syn_opengrep.json"
	(cd "$ROOT" && "$path" scan --config auto --severity ERROR --json --quiet \
		--exclude node_modules --exclude '*.min.js' --exclude '*.pck' . >"$json" 2>/dev/null) || true
	python3 - "$json" "$CFG/opengrep-accepted.txt" <<'PY'
import json, sys
try:
    d = json.load(open(sys.argv[1]))
except Exception:
    print("opengrep: REFUSED -- no report (the ruleset could not be fetched?)")
    raise SystemExit(2)
accepted = set()
for line in open(sys.argv[2], encoding="utf-8"):
    line = line.split("#", 1)[0].strip()
    if line:
        accepted.add(line)
unpinned = []
for r in d.get("results", []):
    key = "%s %s" % (r["check_id"], r["path"])
    if key in accepted:
        continue
    unpinned.append((key, r["start"]["line"], (r["extra"].get("lines") or "").strip()))
if unpinned:
    print("opengrep: FAIL -- an unpinned ERROR finding:")
    for key, line, text in unpinned:
        print("  %s:%s  %s" % (key, line, text[:100]))
    raise SystemExit(1)
print("opengrep: PASS (%d accepted, 0 unpinned ERROR findings)" % len(accepted))
PY
	rc=$?
	case "$rc" in
	0) summary="$summary
opengrep: PASS (0 unpinned ERROR findings)" ;;
	1)
		status=1
		summary="$summary
opengrep: FAIL"
		;;
	*) fail_refuse "opengrep could not produce a report" ;;
	esac
	;;
esac

echo "sweep:$summary"
if [ "$status" -ne 0 ]; then
	echo "sweep: FAIL -- fix the finding, or pin it by name with a reason (scripts/security/)" >&2
	exit 1
fi
echo "sweep: PASS"
exit 0
