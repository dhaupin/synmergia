# T0G06T-SYN-B0SCT: the security sweep is gated

Written 2026-12-31. Everything below was measured on this box with pinned tools
(gitleaks 8.30.1, trivy 0.77.0, opengrep 2.2.0) unless a line says otherwise.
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
