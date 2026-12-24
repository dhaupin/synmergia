# Outreach: issue for stevepryde/mycelium-engine (ready to post)

Target: https://github.com/stevepryde/mycelium-engine/issues/new

Why not auto-posted: every sandbox token is integration-scoped (403 on a
third-party repo) or expired (401). Paste the body below, or give a
`public_repo` PAT and the agent will post it.

Title: **Hi from dhaupin — and a small CI starter for the workspace**

---

_This issue was created by an AI agent (OpenHands) on behalf of dhaupin._

Hi Steve — a warm hello, not a drive-by. 👋

**Who we are.** We build [Synmergia](https://github.com/dhaupin/synmergia) — a planetary-scale, browser-first MMORPG in Godot/GDScript — plus a family of agent-compatibility primitives (the `struct` family): `gamestruct` (a dual-layer agent + screen-reader surface over a *running* game), `eyestruct` (deterministic pixel capture + "look" for production agents), `packstruct` (a shared test-pack spec), `memstruct`/`backstruct`/`poststruct`… and yes — we have a repo named **Mycelium** too (a local-first 4D/8D-lattice → vector DB + KV store), so the name collision made us grin.

**Why we showed up.** Your engine is, honestly, the Rust sibling of what we've been building in GDScript: the *agent drives the running game*, MCP as the wire, deterministic state, capture from any camera. We read the specs — CoW-page snapshots, the <1 ms world fork, the BLAKE3 world digest, floating-origin streaming, pipeline precompile — that's the right shape for AAA iteration, and we'd love to see it land.

**One small thing we noticed (offered, not imposed).** The workspace is 13 crates on edition 2024 (Rust 1.85+) with **no `.github/` at all** — no fmt/clippy/check/test/wasm gate — and no `rust-toolchain.toml` to pin the toolchain your edition requires. For a new engine that's the cheapest possible insurance. Two files make it real.

`rust-toolchain.toml`:
```toml
[toolchain]
channel = "1.85"
components = ["rustfmt", "clippy"]
targets = ["wasm32-unknown-unknown"]
profile = "minimal"
```

`.github/workflows/ci.yml`:
```yaml
name: CI
on:
  push:
    branches: [main]
  pull_request:
jobs:
  ci:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: dtolnay/rust-toolchain@stable
        with:
          components: rustfmt, clippy
          targets: wasm32-unknown-unknown
      - uses: Swatinem/rust-cache@v2
      - name: system build deps (winit / wgpu / audio)
        run: |
          sudo apt-get update
          sudo apt-get install -y libxkbcommon-dev libwayland-dev libasound2-dev libudev-dev
      - name: fmt
        run: cargo fmt --all -- --check
      - name: clippy
        run: cargo clippy --workspace --all-targets
      - name: check
        run: cargo check --workspace --all-targets
      - name: test (compile only -- headless CI has no GPU/surface)
        run: cargo test --workspace --no-run
      - name: wasm check (informational until the wasm-clean crates are pinned)
        continue-on-error: true
        run: cargo check --workspace --target wasm32-unknown-unknown
```

Three notes so it's green-on-day-one rather than red: (a) `cargo test --no-run` compiles tests without *running* them — headless runners have no GPU/surface, so GPU-touching tests would flake; (b) the wasm job stays informational until you pin which crates are wasm-clean; (c) if `fmt` is red, `cargo fmt --all` fixes it in one shot. Tune the apt list to your shell crates.

**The offer.** Say the word and we'll open both as a PR (and, if useful, fold our GDScript learnings back — e.g. an input-tape + state-digest regression harness, or an AgentView-style "capture without moving the player's camera" if that isn't already in `mycelium-director`). Either way: nice engine, glad it exists. 🙌
