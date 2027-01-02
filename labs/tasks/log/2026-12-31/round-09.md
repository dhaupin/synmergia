# Round: the modal law (2026-12-01)

- **The canonical modal's X could not be reached by keyboard.** `InteractionModal` (the in-canvas replacement for the native dialogs whose close buttons never receive web-canvas touches) set `x_btn.focus_mode = FOCUS_NONE`, so Tab could not reach the only way out. Now focusable, named "Close dialog" (a reader says "ex"), and the field/primary action carry names too -- the input's only label had been its placeholder.
- **A modal was never announced.** It is put over the page, never navigated to, so `A11yService.announce(title. body, ASSERTIVE)` on open.
- **Focus did not move.** It now moves into the dialog (the field when there is one, else the primary action) and returns to the opener on close -- closing a dialog no longer dumps a keyboard user at the top of the screen.
- **New gate `test_interaction_modal`** (16 legs: names, focusability, focus in/out, confirm trims + passes text, cancel does not confirm). Registered in DEFAULT_SET, packs regenerated.
- **Follow-up:** nine files still build native `AcceptDialog`/`ConfirmationDialog` (`await dialog.confirmed` shape) -- mouse-usable on desktop, broken on web touch. Converting them is its own round; new work uses `InteractionModal`.
