# The security sweep, gated (T0G06T-SYN-B0SCT)

Written 2026-12-31. Everything below was measured on this box with pinned tools
(gitleaks 8.30.1, trivy 0.77.0, opengrep 2.2.0) unless a line says otherwise.

## 0. The short version

- The baseline sweep the lane ran by hand is now **one gate, on every PR and
  every push to `cairn`/`staging`/`main`**: `sh scripts/security/sweep.sh`.
  It **refuses** (exit 1 on a finding it was not told about, exit 2 on a missing
  or mismatched tool) instead of warning, and `--self-test` plants a fake key to
  prove it can fail.
- **163 raw gitleaks findings -> 1, and that 1 was my own probe.** 147 of the
  163 were the `T<num>-SYN-<nonce>` task-key convention matched by
  `generic-api-key`. The allowlist is by **shape**, not by directory, so history
  prose stays readable and a real key cannot hide in the noise.
- **One finding was fixed by a dependency bump** (`ws` 8.23.1 -> 8.23.4, two
  HIGH CVEs plus two DoS advisories, PR #498, merged). **One was fixed in code**
  (the mycelium bridge turned a table name into a file path, PR #499, held for
  the owner). **One was fixed by config** (dependabot cooldown, in #501).
- **Eleven Julia advisories are pinned with a removal condition**, not silently
  accepted: the bump is PR #500 (held for the owner), and the container runs the
  stdlib-only `server_lite.jl`, so the advisory set is on the dev path only.
- The gate is **not a required check** until a repo ruleset says so, and
  Dependabot *security* updates are still a repository setting. Both are owner
  actions; section 6 says exactly where.

## 1. The gate

`scripts/security/sweep.sh` -- three legs, one summary line each:

| leg | what it gates | on this tree |
|---|---|---|
| gitleaks | secrets in the working tree | PASS, 0 findings |
| trivy | HIGH/CRITICAL vulns + secrets | PASS, no unpinned finding |
| opengrep | static analysis, ERROR severity | PASS, 6 accepted / 0 unpinned |

Design rules, each of which is a defect that was already in the repo:

- **A missing tool refuses.** `resolve()` + `check_version()` mean a host
  without gitleaks exits 2. The alternative -- skipping the leg -- is how a
  gate becomes a green tick that ran nothing.
- **Versions are pinned in the script and checksummed in the workflow.** A gate
  that installs "latest" changes its verdict with no diff.
- **trivy needs `--exit-code 1`.** Its default is 0, so the first version of
  the leg printed two HIGH rows and **passed**. Caught by running it against
  the unfixed lock, not by reading the docs.
- **An accepted finding is pinned by name + reason** (`trivyignore`,
  `opengrep-accepted.txt`). Anything unpinned fails.

### Fails-first, all three legs

| planted failure | result |
|---|---|
| fake AWS key in a scratch file (`--self-test`) | `gitleaks: FAIL` naming file:line; the task-key line beside it stays quiet |
| `ws` 8.23.1 in the lock | `trivy: FAIL`, 2 HIGH rows printed, exit 1 |
| an opengrep ERROR finding not in the accepted list | `opengrep: FAIL` with rule id, path, line |

The workflow runs the self-test **before** the sweep, so a broken install
cannot pass as a clean tree.

## 2. What the sweep found, and where each item went

| finding | disposition |
|---|---|
| `ws` 8.23.1: CVE-2026-162252, CVE-2026-162253, GHSA-25qv-j4h4-x525, GHSA-8862-65x6-997w | **fixed**, #498 (merged). Lock patched in place; sha512 verified against the registry tarball; `bun install --frozen-lockfile` (bun 1.5.0) accepts it and installs 8.23.4 |
| dependabot missing cooldown (opengrep MEDIUM) | **fixed**, #501: `default-days: 7`, `semver-major-days: 14` |
| insecure websocket x2 (`web/config.js`, `network_manager.gd`) | accepted: an https page gets `wss://`, and the GDScript fallback is unreachable from one |
| SQLAlchemy raw query (`mycelium_backend.py`) | accepted as a *values* finding (bound `$n`); the name surface it gestures at was real and is fixed in #499 |
| unverified TLS (`srv/test_nginx_conf.py`) | accepted: a self-signed nginx is the thing under test |
| Dockerfile runs as root x2 | **pinned as an owner decision**: the entrypoint writes under `/app` and the volume permissions were authored for root. Not silently accepted -- it is in `opengrep-accepted.txt` with that sentence |
| julia `HTTP 0.9.17` + `MbedTLS_jll 2.28.2+1` (11 HIGH/CRITICAL) | **pinned** in `trivyignore` with a removal condition; the bump is #500 |

## 3. The untrusted-input boundary

**The mycelium bridge turned a table name into a file path.** `_engine_for`
opens `<root>/<table>.myc` plus a lock beside it, and `insert_many` calls it
*before* any SQL parsing. Measured with the name spelled `../escape`, validator
removed:

```
files after:   ['tables.json']
outside:       [... 'escape.myc.lock' ...]     <- a lock file OUTSIDE MYCELIUM_DATA
meta:          { "../escape": "id" }           <- an arbitrary name written to disk
```

`_relation_name` refuses anything outside `[A-Za-z_][A-Za-z0-9_]*` **by name**,
at the one door that resolves a store; `insert_many` gates its column names
through the same function. Every legal relation on that wire is a plain
identifier, so nothing legal changed. #499 holds it for the owner (behaviour
change): 19 passed (was 18), and the new leg goes red on
`MyceliumBridgeError not raised` when the validator is removed.

**`ws` is the other boundary that was open**, and it is the one a player's
browser reaches: the probe's WebSocket client parsed frames with an uncaught
TypeError, retained backing buffers, blocked the loop and decompressed past the
payload limit -- four DoS shapes in one package. Fixed in #498.

**Not fixed, and named as a decision:** the Dockerfile runs as root. A `USER`
line needs the entrypoint and the volume permissions reworked, which is a
container change nobody can test in this sandbox; it is pinned in the accepted
list with that reason rather than hidden.

## 4. The Julia sidecar (#500, held for the owner)

`Project.toml` pinned `HTTP = "0.9"`, and both HTTP.jl advisories are fixed
only in 1.x. Resolved with julia 1.10.9 (the version the manifest declares) to
HTTP 1.11.1, and proven by running it:

- `orchestrator.jl` -> `SELF-TESTS PASS` (15 legs)
- `server.jl` -> serves; `GET /health`, `POST /register`, `GET /stats` all
  answered on HTTP 1.11.1
- trivy -> the two HTTP advisories are gone

What it does **not** fix, measured after the bump: the remaining ten are
`MbedTLS_jll 2.28.2+1` and `Zlib_jll 1.2.13+1`, both **julia stdlib artifacts**
bound to the julia version. `server.jl` uses only `HTTP.serve`,
`HTTP.Request`, `HTTP.Response` and `HTTP.payload`, all unchanged across the
0.9 -> 1.x boundary, which is why no code moved.

Two facts the owner needs for that decision: the shipped container runs the
**stdlib-only `server_lite.jl`**, so neither HTTP.jl nor its TLS stack is on the
container's request path; and the bump trades 2 out for 1 in (`Zlib_jll`
CVE-2026-85091 arrives with HTTP's `CodecZlib`), net 11 -> 10.

## 5. What this does not cover

- **The gate is not a required check.** `security-sweep.yml` runs on every PR
  and push; making it block a merge is a repository ruleset, which is an owner
  action (`Settings -> Rules -> Rulesets`, add `gitleaks + trivy + opengrep`).
- **Dependabot security updates are still off.** That is a repo setting
  (`Settings -> Code security`), not a file -- the config comment has said so
  since the file was written, and it is still true.
- **`srv/julia-bridge` has no gate at all.** `sidecars-ci.yml` covers
  pg-bridge, redis-bridge, mycelium-bridge and rust-bridge; the Julia bridge is
  exercised by nothing, which is why #500's bump cannot be proven by CI -- only
  by the manual receipts in section 4.
- **The sweep sees what three tools see.** It is not a pentest, and a finding
  they do not model is not "safe"; it is unseen.
