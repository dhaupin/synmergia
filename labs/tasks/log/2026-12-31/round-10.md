# Round: loading states (2026-12-01)

- **`LoadingUI`'s ERROR state had no door.** The enum member and the red status colour shipped; nothing could enter the state, so a failed scene transition fell back to the old scene with no message. `show_error(message, retry)` now shows the error, hides the spinner, and offers a primary "Try again" that re-runs the transition; `GameManager` routes all five load-failure branches through `_direct_change_or_fail` (one `change_scene_to_file` call site left, asserted by the gate).
- **The login button had no busy state at all.** `LoginService.login()` is synchronous (password derivation + `AccountRollup.rebuild_rollup_static`), so the click froze the frame with zero feedback and no double-submit guard. `UIStyles.set_busy(btn, true, "Signing in...")` disables it and swaps the label; `_do_login`/`_do_register` yield one frame first so the label actually paints before the block.
- **The spinner ignored reduce motion.** A loop cannot be "skipped", so it now never starts; the status text and the bar carry the state. The gate has a positive control: with the setting off, the same `_process` calls must rotate.
- **The overlay announced nothing.** It is modal and never navigated to, so its name was never read. Every state change goes through `A11yService.announce()` with one coalescing key (`"loading"`), ASSERTIVE for an error.
- **State changes are applied in the same frame** (`_update_display()` from each `show_*`): the overlay is shown from a handler that then blocks, so waiting for `_process` could leave a second of stale text.
- **The world map's chunked charting had no caption** -- a flat blue square read as a broken map. "Charting the world..." while it paints.
- **`UIPanel.create_loading_indicator()` deleted** (no callers, and its comment claimed an animation it did not have).
- **New gate `test_ui_loading`** (33 legs, registered in DEFAULT_SET, fleet packs regenerated).
