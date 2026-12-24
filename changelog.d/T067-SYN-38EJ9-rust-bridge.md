### Added

- **Native Rust sidecar peer of the Julia orchestrator (`srv/rust-bridge/`).** Same NSC-9 inverted index and the same wire contract, so `MultiIsoService` selects it with `MULTI_ISO_URL=http://127.0.0.1:8091`; 8 Rust tests plus a 13-check live Python probe; the entrypoint starts it fail-soft when the release binary exists.
