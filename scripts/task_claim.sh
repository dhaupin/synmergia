#!/bin/sh
# task_claim.sh -- claim a board row without taking someone else's work.
#
# The board on cairn is the SLOW half of a claim. `creadev-tasks claim` writes a
# file in the lane's checkout, and until that file is pushed, every other lane
# reads the same row as `todo` and takes it. Two rows were taken twice that way
# in one afternoon: T172-SYN-G1C90 (Security had it in #560) and
# T0G2M0-SYN-NV43D (Experiences had it in #555). In both cases the second lane
# found the collision only after reading the code.
#
# So a claim has two signals, and this script checks and then produces both:
#
#   check  -- does any OPEN PR (title, head branch or body) or any REMOTE
#             BRANCH already name this key? A branch named with the key is the
#             claim that was pushed; a PR is the claim that became work.
#   claim  -- check, then claim + index + gate + commit + push, so the board on
#             cairn says who is on the row before the first edit.
#
# Usage:
#   sh scripts/task_claim.sh check <KEY>
#   sh scripts/task_claim.sh claim <KEY> --owner <tag> [--branch <name>]
#
# Exit codes: 0 free / claimed, 1 the key is already in flight, 2 could not tell.
set -u

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT_DIR" || exit 2

usage() {
        sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'
        exit 2
}

resolve_cli() {
        npm exec --yes --package=@creadev.org/tasks@0.5.0 -- \
                sh -c 'readlink -f "$(command -v creadev-tasks)"' 2>/dev/null | tail -n 1
}

# What already names this key: remote branches, then open PRs.
already_in_flight() {
        key=$1
        found=""

        branches=$(git ls-remote --heads origin 2>/dev/null | sed 's#.*refs/heads/##')
        if [ -z "$branches" ]; then
                echo "task_claim: cannot list remote branches (git ls-remote failed)" >&2
                return 2
        fi
        hits=$(printf '%s\n' "$branches" | grep -F "$key" || true)
        if [ -n "$hits" ]; then
                found="$found$(printf '%s\n' "$hits" | sed 's/^/  branch: /')
"
        fi

        if command -v gh >/dev/null 2>&1; then
                prs=$(gh pr list --state open --limit 200 \
                        --json number,title,headRefName,body \
                        --jq '.[] | "\(.number)\t\(.headRefName)\t\(.title) \((.body // "") | gsub("\n"; " "))"' 2>/dev/null)
                if [ -z "$prs" ] && [ $? -ne 0 ]; then
                        echo "task_claim: gh could not list open PRs; branches only" >&2
                fi
                if [ -n "$prs" ]; then
                        prhits=$(printf '%s\n' "$prs" | grep -F "$key" || true)
                        if [ -n "$prhits" ]; then
                                found="$found$(printf '%s\n' "$prhits" | cut -f1-3 | cut -c1-160 | sed 's/^/  PR #/; s/\t/ | /g')
"
                        fi
                fi
        else
                echo "task_claim: no gh on PATH; checked branches only (a PR may still hold it)" >&2
        fi

        if [ -n "$found" ]; then
                printf 'task_claim: %s is ALREADY IN FLIGHT:\n%s' "$key" "$found"
                return 1
        fi
        echo "task_claim: $key is free (no open PR, no remote branch names it)"
        return 0
}

do_claim() {
        key=$1
        owner=$2
        branch=$3

        already_in_flight "$key" || exit 1

        CLI=$(resolve_cli)
        if [ -z "$CLI" ] || [ ! -f "$CLI" ]; then
                echo "task_claim: could not resolve the tasks CLI" >&2
                exit 2
        fi
        node "$CLI" claim "$key" --owner "$owner" || exit 2
        node "$CLI" index labs/tasks >/dev/null 2>&1
        python3 scripts/tasks_log.py index --all >/dev/null 2>&1
        sh scripts/tasks_gate.sh >/dev/null 2>&1 || {
                echo "task_claim: the tasks gate is red -- fix the row before claiming" >&2
                exit 2
        }

        git add labs/tasks
        git -c user.name="${GIT_AUTHOR_NAME:-openhands}" \
            -c user.email="${GIT_AUTHOR_EMAIL:-openhands@all-hands.dev}" \
            commit -q -m "BOARD: claim $key

The claim is only real once it is on cairn, so it goes with the first push.

Co-authored-by: openhands <openhands@all-hands.dev>" || {
                echo "task_claim: nothing to commit (already claimed?)" >&2
        }

        if [ -n "$branch" ]; then
                git push -q origin "HEAD:refs/heads/$branch" || {
                        echo "task_claim: PUSH FAILED -- the claim is local only, tell the board" >&2
                        exit 2
                }
        else
                git push -q origin HEAD || {
                        echo "task_claim: PUSH FAILED -- the claim is local only, tell the board" >&2
                        exit 2
                }
        fi
        echo "task_claim: $key claimed by $owner and pushed -- the board on cairn says so"
}

cmd=${1:-}
case "$cmd" in
        check)
                [ $# -ge 2 ] || usage
                already_in_flight "$2"
                ;;
        claim)
                [ $# -ge 2 ] || usage
                key=$2
                owner=""
                branch=""
                shift 2
                while [ $# -gt 0 ]; do
                        case "$1" in
                                --owner) owner=${2:-}; shift 2 ;;
                                --branch) branch=${2:-}; shift 2 ;;
                                *) usage ;;
                        esac
                done
                [ -n "$owner" ] || usage
                do_claim "$key" "$owner" "$branch"
                ;;
        *) usage ;;
esac
