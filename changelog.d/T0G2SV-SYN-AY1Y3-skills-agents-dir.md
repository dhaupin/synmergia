### Fixed

- **The eight repo skills now live where an agent runtime loads them
  (T0G2SV-SYN-AY1Y3).** They sat in `skills/<name>/SKILL.md`, which no loader
  reads, so every one of them was invisible to an agent unless a human pasted
  it in. `git mv` moved all eight to `.agents/skills/<name>/SKILL.md` --
  OpenHands' repo-skill path (older builds read `.openhands/skills/`). A
  symlink would not have worked: the loader skips a skill path that resolves
  through one. [`skills/README.md`](../skills/README.md) stays as the index and
  points at the new path. A running conversation keeps the copy it booted with,
  so the move reaches an agent when a NEW conversation starts.
- **All eight heads were invalid YAML, and that is why the gate exists.** Each
  `description` held a bare `": "` (`description: Art tooling for Synmergia:
  ...`), a mapping value inside a plain scalar, so a strict parser refuses the
  document and the loader registers nothing -- the skills would have moved into
  a loaded path and still been invisible. Every value is quoted now, and
  `scripts/check_skills.py` (a step in `docs-ci.yml`, dependency-free) fails an
  unquoted head, a missing key, or a `name` that disagrees with its folder.
- **The image steps name a tool the host actually has.** `art-tooling` sec 1
  described only Freebuff's `generate_image` / `cloud_image_link`, so an
  OpenHands lane had no door and no honest way to say so. It now opens with the
  host table: Freebuff uses the built-in keyless tool; OpenHands has none and
  uses inference.sh `belt` (`belt login`, or `INFERENCE_API_KEY` /
  `printf %s "$KEY" | belt login --key-stdin` for a headless box), with
  `belt app run openai/gpt-image-2-6-flare --input '{"prompt": "..."}'` and
  `falai/flux-dev-lora` as the image apps. It states plainly that with `belt`
  missing or unauthenticated every image step is BLOCKED -- no file is written,
  there is no keyless fallback, do not substitute a placeholder -- and that no
  key ever goes in the repo, a brief or a PR body. `images` and `icons` point at
  that section instead of assuming the Freebuff tool.
