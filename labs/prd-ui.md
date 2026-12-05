# PRD - UI: one theme, one scale, one vocabulary

> **Status:** ACTIVE 2026-12-01. `UIThemeData` (tokens) + `UITheme` (the built
> `Theme`) are the enforcement point. `UIStyles` keeps the palette and the
> factory helpers; it is no longer the only thing standing between the game
> and Godot's stock theme.
>
> **Law it obeys:** [`AGENTS.md`](../AGENTS.md) law 1 (define from schema +
> data) and law 2 (one source per concept). The tokens are data; the theme is
> a service; a panel that hardcodes a corner radius is drift.

## 1. Why this exists

The UI had a style *guide* and no style *enforcement*. Measured on
2026-11-30 over `game/ui/` (86 files):

| Signal | Count | What it means |
|---|---|---|
| `Color(...)` literals | 331 | the palette is not the only source |
| `StyleBoxFlat.new()` sites | 68 | each one re-decides radius/border/padding |
| distinct corner radii | 2, 3, 4, 6, 8, 90 | six answers to "how round" |
| `Button.new()` sites | 205 | 35 of them style themselves |
| raw `create_tween()` | 25 | 4 use the accessible helper |
| panels hand-rolling a header | 31 | 31 title sizes |
| overlay dim alphas | 0.3, 0.55, 0.6, 0.7, 0.8, 0.9 | six answers to "how dark" |
| distinct font sizes | 8..48 | no scale |
| `gui/theme` in `project.godot` | none | every unstyled Control used the engine default |

A player reads that as "half of this is a product and half is a prototype",
because it is literally two visual languages on one screen. The fix is not a
repaint; it is an enforcement point that a Control cannot opt out of by
forgetting to call a helper.

## 2. The shape

```
game/data/balance/ui_theme.tres      <- the values (designer edits this)
game/core/schemas/ui_theme_data.gd   <- the shape + validate()
game/core/ui/ui_theme.gd             <- UITheme.build(): tokens -> Theme
game/ui/components/ui_styles.gd      <- the palette + factory helpers (kept)
```

`UITheme.apply_root(get_tree().root)` is called once per process, from the
HUD (`ui/hud/hud_layer.gd`) and the main menu (`ui/menus/main_menu.gd`). A
`Theme` on the `Window` is inherited by every `Control` below it, in menus,
HUD and dialogs alike, across scene changes.

### The token ladder

| Group | Steps | Default |
|---|---|---|
| type | caption / small / body / label / title / display | 10 / 12 / 14 / 16 / 18 / 24 |
| space | xs / sm / md / lg / xl | 4 / 8 / 12 / 16 / 24 |
| radius | sm / md / lg | 4 / 6 / 8 |
| motion | fast / base / slow | 0.12 / 0.20 / 0.32 |

`validate()` refuses a scale that does not climb, a zero size, a negative
space or radius, a non-positive motion, or a font path that does not resolve.
A refused record builds the schema defaults: a broken token file costs a
consistent look, never a blank screen.

### The vocabulary

| Kind | Type variation | Use |
|---|---|---|
| Button | (default) | ordinary action |
| Button | `PrimaryButton` | the one call to action on a screen |
| Button | `DangerButton` | destructive action |
| Button | `GhostButton` | secondary action that must not compete |
| Button | `TabButton` | a stop in a tab bar |
| PanelContainer | (default) / `CardPanel` | panel surface |
| Label | (default) | body text |
| Label | `CaptionLabel` | metadata, hints |
| Label | `TitleLabel` | panel heading |
| Label | `DisplayLabel` | hero / splash |
| Label | `MutedLabel` | de-emphasised body |

Anything outside this table is drift. A new visual kind is a new entry here
and in `UITheme`, not a private `StyleBoxFlat` in one panel.

## 3. Migration ladder (the polish lane)

The theme makes new work consistent by default. It does not retro-fix 331
literals. The order, highest visual return first:

1. **Buttons (205 sites).** DONE -- see section 3g.
2. **Panels.** DONE -- see section 3f.
3. **Font sizes (16 values).** Snap to the six rungs. A size that does not
   map to a rung is a missing rung, not an exception.
4. **Overlay dim (6 alphas).** One constant in `UIStyles`, derived from the
   tokens.
5. **Motion (25 raw tweens).** Route through `UIStyles.create_accessible_tween`
   so reduce motion actually applies (see section 5).
6. **Focus.** `UIStyles.create_focus_style` is already used 107 times; the
   theme's `Button/focus` makes it automatic for buttons.

Each step is independently shippable and testable. Do not do all six in one
PR: a 331-literal sweep is unreviewable, and the theme means the sweep is no
longer urgent for new code.

### Status (2026-12-01)

| Step | State |
|---|---|
| Factories read the tokens | DONE. `create_panel_style` / `create_overlay_button_style` take radius and padding as RUNGS read from `UIThemeData`; a literal there is now a bug. `create_focus_style` keeps its explicit radius argument. The hand-built button factory (`create_button_style` / `apply_button_styles` / `_make_button_stylebox`) is DELETED -- its last caller moved to a variation, and a factory that builds a button stylebox invites the next caller to bypass the theme. |
| CTA is a variation | DONE. `apply_cta_button` sets `PrimaryButton` and no longer builds a private green stylebox or hand-sets four font colours. |
| Menus on the theme | DONE. `main_menu` (quit), `login` (login/register), `lobby` (play/create/delete/logout) and `character_select` (back) dropped their `create_button_style()` copies; `UIStyles.ensure_theme()` attaches the theme to whichever window they land in, so a menu built before the HUD still looks finished. |
| Tab stops | DONE for `skill_academy_ui` (six tabs) and the chat channel bar: `TabButton` + `toggle_mode`/`button_pressed`, no per-tab `normal` override. |
| Font sizes | DONE. 184 `.gd` literals and 28 `.tscn` overrides snapped to the six rungs; `test_ui_type_scale` fails on a seventh size (section 3c). |
| Overlay dim | DONE. One authored `scrim_alpha` (0.6); `UIStyles.scrim(weight)` for every veil; the dead `background_overlay` palette entry (0.7 / 0.9) is gone; high contrast multiplies by 1.5 and lands on the retired 0.9. |
| Motion | DONE. 16 call sites use `create_accessible_tween`; the 12 that must keep real time carry a reasoned `ui-motion-exempt` marker, and `test_ui_motion` fails an unmarked raw tween. |
| Inspect (tooltips) | DONE for all five kinds: item (inventory, quick access), ability (action bar), player (party frames), NPC/player (target frame), quest (quest list). `TooltipManager.attach()` installs hover AND long-press in one call, anchors the panel to the control, dismisses on an outside touch, and carries the control's secondary action as a 44px button. |
| Secondary actions | DONE. `SecondaryGesture` gives every right-click affordance a long press. Where the control is also inspectable the action moves INTO the tooltip panel (inspect beats action), so a destructive verb never rides the same gesture as inspection. |
| Wheel-only affordances | DONE. Minimap zoom is the ZoomSlider (wheel stays a shortcut); chat scrollback gained drag-to-scroll with re-armed follow at the bottom. |
| Modals | DONE. One veil (`UIStyles.scrim()`, high-contrast aware) that always covers the SCREEN (the modal joins the host's CanvasLayer, so a small panel cannot leave the world live around the question), one door (`InteractionModal`, primary / ghost / danger variations), and a focus law: announced on open, focus taken (the field, else the primary), focus given BACK to the opener on close, and the X focusable and named "Close dialog". No native `AcceptDialog`/`ConfirmationDialog` anywhere under `ui/`. `test_interaction_modal` + `test_menu_back_stack` gate it. |
| Loading states | DONE. Three doors, one law: a wait that changes the screen is the full-screen overlay (LOADING/PROGRESS/SUCCESS/ERROR + retry, threaded load with real progress); a wait that does not change the screen is the button (`UIStyles.set_busy`, disabled + "Signing in..."); a wait inside a panel is a status line ("Charting the world..."). A spin never starts under reduce motion, every state change is announced, and a hidden overlay never takes the pointer. `test_ui_loading` gates all four. |
| The surface | DONE. Zero `StyleBoxFlat.new()` calls remain in `ui/` outside `ui_styles.gd`: a panel is `create_panel_style`, a dot/tint/fill is `create_solid_style`, a chip is `create_overlay_button_style`, a bar is the theme's `ProgressBar` pair + `apply_bar_styles(fill_colour)`. Radius takes a rung or one of two SHAPES ("none" = square, "round" = pill/circle). `test_ui_buttons` fails a hand-built box anywhere in `ui/`. |
| Buttons | DONE. The 14 hand-built button styleboxes are gone: a HUD chip is `UIStyles.apply_overlay_button` (one authored `overlay_alpha`, rung radius/padding), a context row and a menu row are `GhostButton`, the destructive actions (leave/disband/drop/abandon) are `DangerButton`, the report CTA is `PrimaryButton`. `test_ui_buttons` fails a hand-built `add_theme_stylebox_override` in `ui/` unless it passes a factory or carries a reasoned `ui-button-exempt` marker, and fails a `theme_type_variation` the theme does not register. |
| Panels | DONE. `create_panel_style` pads by the `lg` token and takes radius/pad RUNGS; `UIPanel.create_header_row` is the one title row (12 copies deleted); the `TitleLabel` variation is the heading and the accent is authored once; `_setup_header` is called (it had no caller, so eleven panels' authored titles never rendered); turning high contrast OFF no longer repaints a panel's own border. `test_ui_theme` fails a hand-built header row. |
| The contract | DONE. A panel's `open`/`close`/`toggle`/`is_open`, its `get_panel`/`get_content` accessors and `show_notification` are the BASE's. `SkillAcademyUI` shadowed nine of them with stubs -- `get_panel()` returned null, which silently disabled `_clamp_panel_to_viewport()` because the guard reads it, and `set_title`/`set_panel_size`/`show_notification` were `pass` -- and four social panels copied `show_notification`, all four painting success green ("Failed to leave the guild." in success colour). The other half was the DOOR: MenuManager's ESC / toggle / Back path flipped `visible = false` instead of calling the panel's `close()`, so `_is_open` stayed true forever, `_on_close()` never ran (the bank never closed its vault) and a hidden panel still answered "open". Open and close now route through the panel, and the fallback re-arm for a non-panel entry keeps the one `any_ui_open()` predicate. `test_panel_contract` fails a stubbed or copied contract method, fails a close door that hides before it closes, and drives the real panel (`open` -> `is_open`, `close` -> not `is_open`, `show_notification(_, false)` -> error colour). |
| The content hook | DONE. Twelve panels built their body in a private `_setup_ui()` called after `super._ready()`, so content landed after the header pass -- the reason for the deferred second header pass. All twelve use `_setup_content()` now; `admin_dashboard` became a real panel (base shell, standard header, and the `closed` signal `admin_toolbar` was already connecting to). Two reasoned exemptions (`action_menu` lazy builder, `loading_ui` non-panel overlay). `set_panel_size()` in `_setup_panel()` used to be dropped to a null Panel (premium_shop, agent_roster rendered at the base 400x500); it is remembered and applied now. `test_panel_contract` legs 8-10 gate it, both negative controls run. |

## 3o. One box per panel: `Content` was a second Main

`UIPanel._setup_base_panel` gives every panel a `Main` VBox, and the standard
header pass fills it (`Header` at index 0, title, spacer, close X). But
`add_content_to_panel(panel)` -- the helper four panels call to get "the content
box" -- built a **sibling** VBox named `Content` beside `Main`. So the header
attached to one box and the body lived in the other, and a panel's height was
split between an expanding empty box and a minimum-height body
(`action_bar`, `quick_access_bar`, `action_menu`, `shop_ui`).

The helper now returns `Main` (creating it only if a subclass built a Panel
without one), and `get_content()` reads the same node. One box: the header and
the body are children of one container, and the panel's `SIZE_EXPAND_FILL`
applies to the content that needs it.

Gate: `test_ui_theme`'s panel-surface section builds a base panel, calls
`add_content_to_panel`, and asserts the returned node IS `Main`, that no
`Content` sibling was created (the panel still has exactly one child), and that
`get_content()` reads the same box. Reverting the helper to the sibling box
fails two legs.

## 3q. One hook: `_setup_content`, not a private `_setup_ui`

`UIPanel._ready()` is a fixed pass: `_setup_panel` -> `_setup_base_panel` ->
`_setup_header` -> `_setup_standard_header` -> `_setup_content`. Twelve panels
built in a private `_setup_ui()` that their own `_ready` called **after**
`super._ready()`, so their body landed in `Main` *after* the header pass had
already run. That is the only reason the base carried a **deferred second**
`_setup_standard_header` pass ("subclasses that build their Main after
super._ready() had no Main yet"), and it is why every one of those panels had a
"the hook ran before the build" bug at some point (quest_ui's tab row, the
achievement panel's filter row, settings_panel's header).

All twelve now build in `_setup_content()`:

| Panel | Was |
|---|---|
| `quest_ui`, `title_ui`, `bank_ui`, `faction_ui`, `achievement_ui` | `_setup_ui()` after super |
| `action_bar`, `quick_access_bar`, `chronicle_ui`, `sky_almanac_ui`, `settings_panel` | same |
| `admin_dashboard` | no hook at all: a hand-rolled full-rect `VBox` on `self`, its own title bar and a `Button.new()` X, and no `super._ready()` |

`admin_dashboard` is the one that was not a panel in any sense: it is now the
base shell (Panel -> Main -> Header + `Tabs` + status bar), and it declares the
`closed` signal `admin_toolbar` had been connecting to since it was written
(the F12 toggle errored on every open).

Two exemptions, pinned in `test_panel_contract` with reasons:
`action_menu` (its `_setup_ui` is a **lazy** builder `show_menu()` calls on
first use, guarded by `_menu_panel == null`) and `loading_ui` (the boot overlay
is deliberately not a panel: it frees the auto-built Panel and draws
full-screen on `self`).

**The size fix this uncovered.** `_setup_panel()` runs *before*
`_setup_base_panel()`, so `set_panel_size()` there wrote to a null `get_panel()`
-- `premium_shop_ui` (460x520) and `agent_roster_ui` (440x500) rendered at the
base 400x500. `set_panel_size` now remembers the request and `_setup_base_panel`
applies it.

Gate: `test_panel_contract` legs 8-10 -- no UIPanel subclass defines
`_setup_ui()` (the two exemptions must still be real, and the list may not
grow), a size authored in `_setup_panel()` reaches the Panel, and the admin
dashboard is one box (Panel holds only `Main`, `Header` in it, `Tabs` on
`Main`). Negative controls run: re-adding `_setup_ui()` to `quest_ui` fails leg
8; restoring the hard-coded 400x500 fails the size leg.

## 3n. One tab row: the variation was registered, nobody used it

`TabButton` has been in the theme since it was written -- flat when off, accent
when on, `font_pressed_color` gold -- and §3g counted it among the five button
kinds. It had two users (`chat_ui`, `skill_academy_ui`) and one factory
(`UIStyles.create_tab_button`) that **never set the variation**, so every
caller of the factory got a plain Button and re-painted the states by hand:

    btn.button_pressed = (i == active_index)
    btn.add_theme_color_override("font_color",
            UIStyles.COLORS.accent_gold if active else UIStyles.COLORS.text_secondary)

Five panels carried that loop (`character_panel`, `quest_ui`, `bank_ui`,
`shop_ui`, and `character_panel` a second time inside a private
`_create_tab_button` copy of the factory). Two consequences, both real:

- **"Which tab is active" was a per-panel colour decision.** Four panels agreed
  by copy-paste, and nothing stopped a fifth from picking another gold.
- **Two tabs could be lit at once.** Each panel synced `button_pressed` by
  index; a `ButtonGroup` is what makes that impossible by construction.

The answers, in order:

- `UIStyles.create_tab_button` sets `theme_type_variation = "TabButton"`, keeps
  the 100 px stop (a tab that hugs its text reads as one run of words -- the
  round-12 screenshot), and paints nothing else.
- `UIStyles.create_tab_row(tabs, on_select)` builds the whole bar: buttons from
  the factory, one `ButtonGroup` (exclusive, `allow_unpress` off), the first tab
  on, and `on_select` bound to each tab's `id`. A panel adds the row and tracks
  the buttons only for keyboard shortcut switching.
- The five hand-painted loops are gone; a panel now sets `button_pressed` and
  lets the variation paint the stop.

Gate: `test_ui_buttons` `_test_tabs` -- the factory is the variation, is a
toggle with a hit-sized stop, and installs no colour override; the row is
exclusive (pressing the second unpresses the first) and binds the tab id; and a
scan fails any private `func ...tab_button(...)` outside `ui_styles.gd`, the
shape `character_panel` had. The scanner is self-tested against a synthetic
copy and against the shared call, so a scan that stops matching fails instead
of reporting clean.

### What is NOT a tab row, and why (checked, not assumed)

Three surfaces look like tab bars and are deliberately not one:

- **`chat_ui` channel tabs.** Per-channel hues are data (`{"id": SAY, "color":
  ...}`), so the row's palette is not the truth there. They also already own
  exclusivity correctly: `_set_active_channel` writes `button_pressed` for
  every channel, so two can never be lit. Migrating would trade a working
  loop for a `ButtonGroup` plus a per-item colour pass -- churn, not a fix.
- **`combat_log` filter buttons.** These are MULTI-select: damage and healing
  can both be on. A `ButtonGroup` is single-select by definition, so the row
  would be wrong here; each chip's `font_color` is its category colour
  (damage red, heal green), authored where the category is.
- **`buff_bar` / `settings_panel` toggles.** Same shape: independent toggles,
  not a selection.

The law is "a selection is a row"; a set of independent filters is not a
selection. If a future surface needs "one of N", it is `create_tab_row`.

## 3p. The letter labels: two strips, one law -- a word does not fit, so the label is a picture

Two HUD surfaces labelled themselves with letters because the widget is small:
the mobile cluster's six verbs (`ATK` / `JMP` / `CRH` / `DSL` / `MNT` / `ACT` on
64 px circles) and the minimap's ten layer chips (`P` / `N` / `E` / `Q` / `*` /
`$` / `W` / `G` / `A` / `T` on 22x16 chips, plus `M` for the world map).

That is the type ladder's problem at the other end: a 64-96 px circle, or a
22 px chip, cannot hold a word, so the layout answered with an abbreviation --
and an abbreviation is only a label if you already know the layout. A sighted
newcomer reads six consonants; a reader reads whatever `accessibility_name`
says, which is why the two labels had already been separated (#140).

- **The six verbs are icons; the four abilities keep their digit.** A digit is
  not an abbreviation -- it names the keyboard slot it mirrors -- so
  `ability_1..4` still read `1..4`, and the six verbs carry a white silhouette
  from `res://ui/textures/touch/`.
- **The layer chips are icons too, tinted by their layer.** Ten chips in a
  190 px plaque means a 22x16 box: no room for a word, and a letter there is
  only a legend for a player who already knows the map. Each chip wears its
  layer's silhouette from `res://ui/textures/map/`, tinted with that layer's
  colour, so the strip still reads as ten meanings and not ten identical
  marks. `icon_max_width` (13 px) is a **theme constant**, not a property --
  assigning the property errors and silently skips the tint that follows it.
- **A high-contrast pass re-tints from the chip's own meta, not its current
  colour.** `_tint_toggle_icon` reads `layer_color` off the button, so flipping
  the mode back does not leave the high-contrast hue stuck; reading the live
  icon colour would make it sticky.
- **White on transparent, tinted at the button.** One PNG serves the normal and
  the high-contrast palette because the Button paints it with
  `icon_normal_color`. On the cluster the cap is `0.58 * min(w, h)`, so the
  mark breathes inside the circle at every size the cluster authors; on the
  layer chips it is a flat 13 px.
- **The art is generated, and the generator is the source.** `scripts/gen_hud_icons.py`
  mints both groups (`touch`, `map`) from primitives (segment, disc, ring,
  upper arc, filled triangle, dome, box) at 4x supersampling and writes a 64x64
  RGBA PNG through `gen_icons.write_png` -- the one PNG writer this repo has,
  not a second copy. A group is a directory plus a name->shape map, so a third
  strip is a table entry, not a third script. `--check` re-derives every
  file and fails on drift, and `godot-ci.yml`'s `plan` job runs it, so a
  hand-edited PNG is caught the same way a stale embedded bundle is.
- **A name is not a label and a label is not a name.** `ACTION_VERBS` is a
  const now (it was a local map inside the build loop), so `test_hud_icons` can
  prove every action in `DEFAULT_BUTTONS` still has a spoken verb. Losing the
  glyph must never lose the name.
- **`test_hud_icons` holds both halves for both strips**: every icon path
  resolves to a 64x64 texture with ink (an all-transparent PNG renders as an
  empty button and would pass a path check), no iconed button carries visible
  text, no text button is a letter pair, and every control keeps the
  `accessibility_name` it was given. The minimap half spawns the real node and
  reads the buttons it built -- the layer list is local to the builder, so the
  live tree is the only honest witness. Proven both ways: `CRH`
  restored as a text label fails `'crouch' is not a letter abbreviation`, and a
  blanked `attack.png` fails `has ink (0 of 1024 sampled pixels)`.
- **A texture leg reads the IMPORTED image**, so a freshly minted PNG needs
  `godot --headless --path game --import` before the gate sees it -- the same
  cache rule that applies to a new `class_name`. CI imports from scratch.

## 3q. The icon door: one resolver, one placeholder, one vocabulary

Three separate defects, one cause: nothing checked that the icon a line of
code named actually existed.

- **The vocabulary was declared, not shipped.** Nine container types
  (`container_config_data.gd`), four target-frame role marks, three faction
  relations and two effect defaults named pngs that were never minted. The
  target frame's marks DID have readers, so those thirteen quietly rendered as
  the resolver's grey placeholder -- a missing texture is a null, not an error.
  The nine container icons are the other case: no reader yet
  (`ContainerUI.show_container` takes a `container_type` and discards it), so
  they were a declared vocabulary with neither art nor a consumer. Minting them
  makes the field honest; wiring the header mark is the next step in this lane,
  not a fix that belongs in an icon sweep.
- **Two of those paths pointed into `game/assets/`**, retired long ago, so the
  faction icon could not resolve for ANY relation and the buff/debuff defaults
  could not resolve at all.
- **`scripts/gen_icons.py` scanned only `.tres`.** It is the script that mints
  placeholders and it already failed when a referenced path was missing -- but
  the container icons are declared in **GDScript**, and some are passed as an
  inline argument (`IconResolver.get_icon_for_path("...png")`) rather than an
  `icon_path =` assignment. Sixteen declarations were invisible to it.

The fix is the door, not the sixteen files:

- **The scan is "every png literal in the tree"** (`.gd` and `.tres`, `%s`
  templates skipped, tests excluded because a fixture may name a path on
  purpose). The 17 placeholders that came out of it are a consequence; the
  scan is the law.
- **Names composed at runtime are declared once.** `RUNTIME_COMPOSED` in the
  generator lists the vocabularies that have no literal to scan -- the three
  faction relations and the two effect defaults -- so they are minted whether
  or not a call site spells them.
- **`gen_icons.py --check` writes nothing and exits non-zero on residue.** It
  runs in CI's `plan` job beside the HUD generator's `--check`.
- **A placeholder must carry ink.** `test_icon_paths` samples every png under
  `res://icons`, `res://ui/icons` and `res://ui/textures` and fails on a fully
  transparent one. That leg existed because `blade()` -- the sword/dagger/
  spear/axe motif -- tested a band on two rotated axes whose ranges never
  overlap inside a 32 px tile, so four shipped weapon icons were blank while
  every path check passed.
- **One resolver, one placeholder, memoised.** `IconResolver` holds ONE shared
  grey tile (it used to allocate an `Image` and an `ImageTexture` on every
  miss) and a bounded path memo that also caches misses. `get_icon_for_path`
  always returns something; the new `try_icon` returns null, for a caller that
  has its own answer for a missing icon (the touch cluster falls back to its
  text label). The touch cluster loads through it now, so a strip and a panel
  cannot disagree about how art is fetched.
- **Aliases are data.** `FACTION_ALIASES` maps `enemy`/`hostile` and
  `ally`/`friendly` once instead of comparing strings in a loop; the enum a
  caller passes can grow without touching the loader.

Proven, not asserted: deleting `ui/icons/bank.png` fails the existence leg and
names the path; blanking `ui/textures/icons/role_tank.png` fails the ink leg;
making the fallback allocate per call fails the two "one shared instance" legs.

## 3r. The panel says what it is: one title, one mark, one spoken name

A panel is a place the player does business, so it has to answer three
questions in the same row: what am I, which one is open, and how do I leave.
The X answered the third (`3f.1`). This round answered the first two, and the
answers were all missing for the same reason -- a contract with no reader.

- **`get_accessibility_info()` had zero readers.** `UIPanel` has returned
  `{"role": "dialog", "label": <title>, ...}` since the first panel, and
  nothing ever applied it. `_apply_accessibility()` set a tooltip and a focus
  mode, so a panel that took focus announced its NODE name -- `A11yService`
  falls back to `ctrl.name`, so a blind player heard "ContainerUI", the spoken
  twin of a letter chip. The base now applies the getter's label and
  description to the shell (one source: the getter), and `set_title` /
  `set_panel_title` re-apply it so a late title renames the panel as well as
  the label. 29 of the 46 surveyed surfaces speak a real title now; the rest
  are scene shells with no `UIPanel` base.
- **The title fallback returned an engine AUTO-NAME.** `_display_title()`
  prettified `String(name)`, and a node that was never given a name carries
  `@Control@63`. That string became the tooltip, and would have become the
  spoken name. An auto-name is not a title: the fallback now returns "" for
  it, and a panel that wants a name calls `set_panel_title`.
- **`set_title` bailed before the accessibility refresh.** When the header was
  not built yet it `return`ed early -- and `shop_ui` builds `Main` in
  `_setup_tabs`, i.e. AFTER `set_title("Shop")`. The label appeared (the
  deferred header pass read `_panel_title`) but the spoken name kept the
  auto-name. The refresh now happens before any return.
- **Three panels had TWO titles.** `ContainerUI`, `channel_settings_ui` and
  `ignore_book_ui` each added a `Title` Label straight to `Panel/Main`, beside
  the standard header's own -- the panel showed its heading twice. One title,
  in the header, reached through `set_title()`.
- **`container_type` was accepted and discarded** (`_unused`), so the nine
  container icons `ContainerConfigData` declares had no reader at all. The new
  `UIPanel.set_header_icon(tex)` primitive puts a mark in the existing header
  row (a leading `TextureRect` named `Icon`, created on first use, sized by a
  font rung so it scales with the title), and `show_container(key, type)` now
  sets it. The bank opens showing the bank.

One perf finding came out of the same pass. `UIStyles._tokens()` returned a
fresh `UIThemeData.new()` on every call while `DataService` had not read
`data/balance/` -- the login and main-menu window, where every label, button
and spacing lookup calls in -- and re-ran `root.get_node_or_null("DataService")`
per call even when cached. There is one fallback record now (not cached as the
ANSWER, so the authored record still takes over the moment it lands) and the
service lookup is memoised.

Gate: `test_panel_a11y` asserts every listed `UIPanel` surface announces its
title, not its node name (self-tested shapes: an unnamed panel and a panel
whose spoken name disagrees with its title both fail); `test_slot_container_open`
asserts one title in the header, the bank mark, and the spoken name;
`test_ui_theme` asserts two token lookups are the SAME record. Reverting
`_tokens()` to allocate fails that leg; the four silent panels above each
failed the a11y leg by name before they were given a title.

## 3s. A colour is a token; a reset is Color.WHITE

`UIStyles.COLORS` has been the palette since the token record landed, and
call sites still wrote the values: 34 colour literals across 20 files were an
exact copy of a palette entry. Two shapes, two different bugs.

- **A theme colour override painted with a literal that IS a token** is a
  re-inline: identical today, silently wrong the moment the palette is
  retuned. Nineteen sites collapsed onto tokens (`font_hover_color`,
  the toast type colours, the tooltip default, the damage-number table, the
  stat legend, the respec button). `notification_toast` is the one that had
  already drifted: its own four-entry type palette was the toast family, not
  the game palette, so a toast and the panel behind it could disagree.
- **A modulate "reset" written as `Color(1, 1, 1, 1)`** is not a text colour:
  it means "no tint". Using a palette token there would tint every icon the
  day the palette tinted text, so the honest form is `Color.WHITE`. Twelve
  sites (action bar, bank, boss bar, buff bar, inventory, party frames, quick
  access, world map) now say so.

Deliberately left as literals, and the gate is shaped so they stay clean:
the compass's eight-band waypoint ladder and the damage-number type table are
*content* -- bespoke hues, not palette values -- and a bespoke hue does not
match a token. A tinted modulate (`Color(1, 1, 1, 0.65)`) is a tint, not a
reset.

Gate: `test_ui_theme` section 3s scans `res://ui` for both shapes with a
self-test per scanner (a token re-inline, a bespoke hue, a comment, a white
reset, a `Color.WHITE` reset, a tweened reset, a tinted modulate). Proven on
the real tree: appending `self.modulate = Color(1, 1, 1, 1)` to a shipped
script fails the leg and names the file.

Two more shapes were the same "say what you mean": `Color(0, 0, 0, 0)` is
`Color.TRANSPARENT` (15 sites: image clears, a default `color_override`) and
`Color(0, 0, 0, 1)` is `Color.BLACK` (15 sites: every text outline on the
minimap, action bar and quick access bar). A translucent black
(`Color(0, 0, 0, 0.9)`, the world map's label shadow) is a different thing and
is not this shape -- if it wants a token, that token should be authored
deliberately (`COLORS.shadow`), not inferred by a scanner.

## 3t. One palette; a fade is a modulate; the ring reads the focus owner

Third pass of the UI-consistency lane. Two of the three items were found by
the gates this pass added, not by reading the code.

**The palette had four homes.** `UIStyles.COLORS` was the palette, and beside
it sat `TEXT_COLORS`, `TOOLTIP_COLORS` and `SKILL_COLORS`. Only one of those
was a rename: `TEXT_COLORS.info` was `(0.4, 0.7, 1.0)` while
`COLORS.info` was `(0.3, 0.6, 1.0)`, so a tooltip's "info" line and a toast's
"info" line were different blues -- the same word, two colours. All three
folded into `COLORS` (`text_secondary`, `text_primary`, `info`, `success`,
`background_dark`, `surface_raised`, `points_available`, `stat_focal`,
`tier_label`). `RARITY_COLORS` stays, and stays an alias: it is
`GameTier.COLORS`, the one five-rung ladder.

**Five dead reads shipped in the skill academy.** `SKILL_COLORS` carried three
keys and the screen read `SKILL_COLORS.tier_mythic`/`tier_legendary`/`epic`/
`rare`/`common`. A Dictionary property read on a missing key is a runtime
error, not a null, so every stat row threw when it tried to colour its tier
letter. They read `RARITY_COLORS.<rung>` now.

**Nine tokens were authored, not inferred.** The previous pass left the
translucent-black label shadow as a literal with a note that it wanted a
deliberate `COLORS.shadow`; it has one. The rest were families that recurred
with the same intent:

| Token | Value | Reads as |
|---|---|---|
| `shadow` | `(0, 0, 0, 0.9)` | a label shadow over a busy surface (world map, loot beam) |
| `text_gold` | `(1, 0.85, 0.4)` | gold as TEXT: a price, a chip, a quest name |
| `caution` | `(1, 0.7, 0.2)` | "read this before you click": bind status, warning toast |
| `dim` | `(1, 1, 1, 0.5)` | the control that is not the live one (drag source, member out of range) |
| `spent` | `(1, 1, 1, 0.3)` | an icon slot with nothing in it yet |
| `surface_raised` | `(0.15, 0.15, 0.2, 0.95)` | the tooltip plate |
| `points_available` | `(0.3, 1.0, 0.5)` | unspent stat points (academy and character sheet) |
| `stat_focal` | `(0.8, 0.8, 1.0)` | the class's focal stat, in BOTH screens |
| `tier_label` | `(0.6, 0.6, 0.6)` | the tier letter beside a stat row |

The focal stat was gold on the character sheet and lavender in the academy --
one concept, two colours. It is `stat_focal` in both.

**A fade is a modulate, not a theme override.** `DamageNumbers._process` wrote
`add_theme_color_override("font_color", c)` once per number per frame. A theme
override is a map mutation plus a theme-changed notification, so each of the
numbers re-resolved its whole theme sixty times a second to change one alpha.
The fade is `label.modulate.a` now; the authored colour is written once at
spawn and stays opaque. The crit glyph's `font_size` is an int, so it only
changes a handful of times per animation -- it is cached on the animation
record and the override is skipped when the size has not moved. The removal
buffer is a reused member instead of an `Array` per frame. `Minimap` skips a
marker position write when the marker is already there: with the player
standing still, every marker was marking itself dirty every frame.

`game/tests/test_damage_numbers_fade.gd` holds the fade legs: half-life is
half alpha, the authored colour stays OPAQUE throughout (that leg is what
fails if the alpha goes back onto `font_color`), the crit size does not
rewrite when it has not changed, and a spent number is hidden and retired.
Negative control: restoring the old override line fails three legs.

**The panel Tab ring never moved.** `UIPanel._cycle_focus` asked the panel for
`get_node_or_null(".")`, which returns the panel itself -- never a ring member
-- so the index never advanced off 0 and every Tab press re-grabbed the first
focusable child (the header X). It also ignored the `shift` it was handed and
queried the live key state instead, and it collected hidden controls as stops
(a focus on an invisible control leaves focus nowhere). It reads
`gui_get_focus_owner()` now, takes the caller's `shift`, and skips what is not
visible in the tree; when focus is outside the panel, Tab enters at the first
stop and Shift+Tab at the last, so the first press is never a no-op.

`game/tests/test_panel_tab_ring.gd` walks the panel's own ring in order, both
directions, across the wrap, past a hidden stop, and from outside the panel.
Negative control: restoring the self-node lookup fails three legs.

Gate, `test_ui_theme` (in DEFAULT_SET): a `modulate` literal that equals a
palette state fails (a state is a token, not a call-site value); the palette
set must be exactly `COLORS` plus `HIGH_CONTRAST_COLORS`; and every
`UIStyles.<PALETTE>.<key>` read must name a key that exists -- the leg that
would have caught the five dead `tier_*` reads. Each scanner has its own
self-tests (an inlined state, the token, a bespoke tint, a missing key, a real
key, a Dictionary method call, an unknown palette name), and the dead-read leg
found `main_menu_bar`'s `COLORS.has(...)` -- a method, not a key -- which is
why the skip list exists.

## 3u. Tab walks focus; a tab button switches the page

`CharacterPanel` overrode `_on_tab_pressed` to switch PAGES on Tab. It read as
deliberate (a tab bar is what Tab looks like it should drive), and it cost the
whole panel: focus never left the tab bar, so the equipment slot buttons, the
sort/organise row and the title list were mouse-only. A keyboard or
switch-access player could open the character sheet and not operate it.

The decision, and the reason it is not "just add arrows":

| Gesture | Owner |
|---|---|
| Tab / Shift+Tab | walk focus through the panel (the base `UIPanel` ring) |
| Enter / Space on a tab button | switch page -- the same control a mouse clicks |
| Left / Right | nobody, in a panel |

Arrows are the conventional page switch, and they are deliberately left
unbound: movement is polled from raw `Input` (`globe_player` reads
`Input.get_vector("move_left", ...)` every frame), and `KEY_LEFT`/`KEY_RIGHT`
ARE `move_left`/`move_right`. A panel-local arrow binding would therefore
switch the page and strafe the character at the same time -- a worse bug than
the one it fixes. Making panels own keys at all is a separate change (gate
movement while a panel is up), and it is not a prerequisite for keyboard
operation: every tab is already a focus stop, so Enter reaches it.

Two things had to be true for that to work, and only one of them was.

- **The tab buttons must be focus stops.** They are `Button`s
  (`UIStyles.create_tab_button`), so they were already `FOCUS_ALL`; the test
  pins it rather than trusting it.
- **Tab must be dispatched BEFORE the viewport's own focus walk.** The
  viewport resolves `ui_focus_next` during GUI input, which runs after `_input`
  and before `_unhandled_input`. `HudHotkeys` handled Tab in
  `_unhandled_input`, so the engine moved focus first and the panel's ring step
  was the SECOND stop of one press -- the same law `test_menu_tab_focus` had
  already recorded for the menus. Tab now has a narrow `_input` handler (every
  other key stays unhandled so a text field eats it first), and it is consumed
  either way: in-game Tab belongs to the panel ring or to the player's target
  cycling (polled, so it never sees the event), never to the viewport's focus
  walk grabbing the first HUD control mid-play.

`game/tests/test_character_panel_tab_nav.gd` (ui set) holds it: Tab steps the
bar without changing the page, Shift+Tab steps back, Enter on a tab button
switches the page and its body, the ring walks from the last tab button into
the visible body (landing on a real `SlotButton`), and the dispatch phase is
pinned by reading `hud_hotkeys.gd` (`KEY_TAB` inside `_input`, absent from
`_unhandled_input`). `HudHotkeys` cannot be preloaded in `--script` mode -- it
names autoloads directly -- so the phase is a source scan and the end-to-end
"one stop per press" leg lives in `test_menu_tab_focus`.

Negative controls performed 2026-12-03: restoring the page-switching override
fails 3 legs (focus stays on Tab0, the page moves, the walk never reaches the
body); moving `KEY_TAB` out of `_input` fails 2.

Still mouse-only, and a feature rather than a fix: the inventory grid slots are
`PanelContainers` with `focus_mode` NONE and no click handler at all -- the
inventory tab is display-only today. Making a slot focusable means giving it an
action to perform (use / equip), which is a use-item verb, not a focus walk.

## 3m. The spacing ladder: five steps, and a gate on the literal

The type scale had sixteen hand-set sizes; the spacing had the same disease one
axis over. `UIThemeData` has carried `space_xs/sm/md/lg/xl` (4/8/12/16/24) since
the token record landed, and layouts ignored it: `add_theme_constant_override(
"separation", 10)` was written 25 times across eleven files, in eight
different values (1, 2, 3, 6, 10, 14, 18, 20). A designer retuning the ladder moved
nothing, because the ladder was not what the panels read.

- **The vocabulary is the token record.** `UIStyles.space("md")` reads
  `space_md`; `UIStyles.snap_space(px)` maps an arbitrary gap to the nearest
  rung. Ties CLIMB, mirroring `snap_font`, so a snapped gap is never tighter
  than the site asked for (6 -> 8, 10 -> 12, 1/2/3 -> 4).
- **A gap is a rung, and a literal is drift -- even a literal that equals a
  rung.** `test_ui_theme` section 3m scans every `.gd` under `ui/` and `core/`
  for `add_theme_constant_override("separation" | "h_separation" |
  "v_separation" | "margin_*", <int literal>)` and fails on the literal.
  Comment lines are skipped (a doc naming the old number is history), and the
  matcher is self-tested against a synthetic offender, so a scan that stops
  matching fails instead of reporting a clean tree.
- **The first version of the leg was weaker than the law it documented.** It
  failed only on a value that was *not* a rung, so `separation, 8` passed --
  identical to `space("sm")` today, silently wrong the moment the record is
  retuned, which is the `COLORS.accent_warning` shape (a hardcoded value where
  the data owns it). 33 rung-valued literals survived that leg. The scanner
  rejects any literal now, and a rung-valued synthetic offender is one of its
  self-test legs, so the tightening cannot silently revert.
- **The migration is 39 sites in 9 files**, snapped to the nearest rung
  (`1/2/3 -> xs`, `6 -> sm`, `10 -> md`, `14/18 -> lg`, `20 -> xl`): 33
  `separation`, 4 `margin_*` (`menu_manager`, `interaction_modal` -- why the
  scan covers margins), and 2 axis separations (`minimap`'s layer-toggle
  container authored `h_separation`/`v_separation` 2, now `xs`; that is the one
  place the sweep moved a pixel).
- **`line_separation` is not on this ladder.** It sets leading inside a text
  block, not a gap between controls, and the rungs (4..24) are far too coarse
  for leading. The matcher excludes it by name rather than by accident.

What is deliberately NOT a rung: `custom_minimum_size` (a control's size is a
layout decision, not a gap), and `0` (no gap is the absence of the decision).
`space()` falls back to `md` on an unknown name, so a typo costs a consistent
gap rather than a crash.

## 3c. The six type rungs, enforced

The theme only governs a Control that does not override it, so the overrides
were the leak: the audit found sixteen sizes (8..48) hand-set across 51 files
plus 28 more in the six menu scenes. They are all on the ladder now.

- `UIStyles.font_rung(step)` returns the authored value for a rung name, read
  from `data/balance/ui_theme.tres` through `DataService`.
- `UIStyles.snap_font(px)` maps an arbitrary size to the nearest rung, and
  **ties climb** (13 -> 14, 15 -> 16, 17 -> 18) so snapping never makes text
  smaller than the site asked for.
- The sweep replaced `add_theme_font_size_override("font_size", 13)` with
  `... , UIStyles.font_rung("body"))` at every site; scene files took the
  snapped number because a `.tscn` cannot call a helper.

The one documented exception is brand type: the main menu wordmark
(`ui/menus/main_menu.tscn`, the `Title` node) stays at 72 px. It is display
type at a display size, not UI type, and the gate allowlists exactly that node
by path -- a second entry needs a deliberate edit to the test.

`UIStyles._tokens()` caches the record for the process, but it caches **only a
real record**. An autoload that builds a Control in its own `_ready` asks for a
rung before `DataService` has read `data/balance/`; caching the schema defaults
at that moment would make the authored `.tres` inert for the whole session.
The gate asserts the fallback is returned but NOT cached, then that the first
post-load call resolves and caches the authored record (negative control:
disabling the guard fails that leg).

Gate: `test_ui_type_scale` (in DEFAULT_SET) -- six rungs that climb, the
resolver reading the authored file, the snap rule, a self-tested matcher, zero
non-rung literals in `.gd`, zero in `.tscn` outside the wordmark, and the
pre-load cache guard.

## 3e. Motion: the helper, and the three things it must not touch

`create_accessible_tween(node, duration)` collapses a one-shot animation to a
single frame when the player asked for reduced motion (it tags the tween
`ui_reduce_motion` so the behaviour is observable). Routing every animation
through it was the wrong reading of the ladder: **speeding up the wrong tween
breaks it.** Three shapes must keep real time, and they are the only
exemptions:

| Shape | Why the helper is wrong | What the site does instead |
|---|---|---|
| looping pulse | `set_speed_scale(1e6)` on `set_loops()` spins forever | never started; `is_reduce_motion_enabled()` gates it |
| dwell | how long a toast rests is reading time; collapsing it hides the message | the fade is collapsed, the interval stays real |
| timer / readout | a 50 ms scheduling tick, or a bar reporting lifetime left | plain tween, no motion to collapse |

Two real bugs surfaced in the sweep. `party_frames`' low-HP pulse was the one
looping tween with **no** reduce-motion gate, so a reduced-motion player got a
flashing health bar -- the most motion-sensitive widget in the HUD. And
`tooltip_manager`'s toast was a single tween mixing a fade with a hold, so a
naive conversion would have made every toast flash and vanish; its fade now
reads `get_animation_duration()` while the hold keeps its authored seconds.

Exemption is an authored line, not a list in a test:
`# ui-motion-exempt: <reason>` on the tween's line or the two above it. A bare
marker with no reason does not count.

Gate: `test_ui_motion` (in DEFAULT_SET) self-tests its matcher (a synthetic raw
tween is caught, the helper and a reasoned marker are not, a reasonless marker
is caught), then requires zero unmarked raw tweens under `game/ui/` and at
least ten `create_accessible_tween` call sites. It caught one site the sweep
had missed while being written, which is the only evidence worth having.

## 3f. The panel surface: one box, one heading, one header row

A panel is three decisions, and each had several answers:

| Decision | The one answer | What was there |
|---|---|---|
| the box | `UIStyles.create_panel_style(...)` | radius was a raw int (8/12/6/4) and **padding did not exist**, so content sat on the border |
| the heading | `theme_type_variation = "TitleLabel"` via `UIStyles.apply_panel_title` | 13 panels hand-set a font size and a colour; 11 chose `text_primary`, 4 chose gold |
| the header row | `UIPanel.create_header_row(title)` | 12 byte-identical copies, each ending in a bare `Button.new()` X with no accessible name |

`create_panel_style(bg, border, border_width, radius_step, pad_step)` takes
RUNGS: `"lg"` is the panel, `"sm"`/`"xs"` are a slot or a row. Padding defaults
to `space_lg` (16), which is the fix for the reported "panels have no padding";
a tight surface says `"sm"`, it does not say 8.

`TitleLabel` is the accent (`accent_gold`) because that is what the standard
header has always painted, and gold is then authored once instead of four times
in four panels.

**Two dead-code findings, both live bugs.**

- `UIPanel._setup_header()` was a documented override with **no caller in
  eleven of twelve panels**, so every authored title in them (`Community
  Voting`, `The Workbench`, `Submit Report`) never rendered -- the panel showed
  the node-name fallback instead (`_display_title()` prettifies `GuildUi` to
  "Guild"). `_ready` now calls `_setup_header()` before the standard pass,
  which then only fills gaps; `create_header_row` also writes `_panel_title`,
  so the screen-reader label and the visible title are the same string.
- `_apply_high_contrast_to_panel`'s OFF branch repainted the generic stylebox
  over the panel, discarding a hand-picked border (the report dialog's warning
  red, chat's gold). It removes only the override it added, tracked by a
  `hc_style` meta.

Gate: `test_ui_theme` section 3f asserts the padded box, the rung arguments,
the accent heading, the header row's shape (variation + no overrides + an
accessible X), and scans every `UIPanel` subclass for a hand-built `Header`
`HBoxContainer` -- self-tested first (a synthetic copy is caught, the shared
row is not).

### 3f.1 The X was never named (the gate said it was)

The 3f gate's leg was called "the header close button is the accessible one"
and asserted a tooltip and a 36x36 box -- never `accessibility_name`. So the
claim held while 20 live panels shipped a close button whose only label was
`X`: a screen reader heard "X, button" on every panel in the game.

- `UIPanel.create_close_button()` now names it, and the name carries the
  SUBJECT: `_close_label()` returns `"Close <panel title>"` (`"Close"` when the
  panel has none), so two stacked panels' X buttons are told apart.
- `set_title()` refreshes it: a title set after the header was built must not
  leave the X saying "Close" (the name must never lag the label).
- The leg now asserts the name. A survey gate, `test_panel_a11y`, walks 26
  panel surfaces and rejects any actionable control whose label is a glyph or
  its own node name -- it found 37 such controls across the set (the 20 X's,
  the world map's `-`/`+`, waypoint's X, a colour picker, and 13 skill-academy
  steppers/pickers). All are fixed; the gate is self-tested (a glyph, a node
  name and an empty label must each be rejected) and non-vacuous (un-naming the
  X fails it with the 20 offenders listed).

### 3f.2 The rest of the UI, and the dialog a palette typo had emptied

3f.1 swept `ui/components`. The wider sweep -- social, menus, respawn,
community, admin, targeting: 20 more surfaces, 87 controls -- found the same two
shapes a second time (12 stat steppers on the character sheet announced `-`/`+`;
the admin shell's close button had no name at all, so it announced `@Button@195`).
Both are named now, and the survey covers all 46 surfaces.

The sweep also found a bug that was never about labels. `report_dialog.gd`
passed `UIStyles.COLORS.accent_warning` to the panel style -- a key the palette
never had (`git log -S` says it never existed). A missing key on a const
Dictionary is a silent throw, so `_setup_panel()` died on its first call and the
player report dialog built its header and nothing else: no type picker, no
description, no Submit. The safety surface a player reaches for when something
is wrong had never worked, and no test noticed because a truncated build raises
no error a test can see -- only the console line.

- The border is `UIStyles.COLORS.error` (the warning red the design calls for).
- Three legs now pin the class of bug:
  - **the report dialog builds its form** (>= 4 controls, and one announces
    "Submit Report") -- it built 1 before the fix;
  - **every `UIStyles.COLORS.<key>` reference resolves** -- a static scan of all
    506 source files (538 references), with `.has()`/`.get()` read as methods
    rather than keys, and self-tested against a bogus key;
  - **every listed surface builds an actionable control** -- a surface that
    builds nothing is a build abort, not an empty panel. `target_frame` and
    `follow_manager` are listed as `CONTROL_FREE` on purpose (a display and a
    state manager), and a leg fires if either grows a control that would then
    go unnamed.
- A screen whose controls live in a `.tscn` (login, lobby, main menu, character
  select, the cards, the report dialog, respawn, voting) is instantiated as a
  SCENE by the gate. `script.new()` on those builds an empty shell -- which is
  exactly how the login screen can pass a naming sweep while naming nothing.

## 3l. The pointer law: one gesture, one driver

`core/input/pointer_law.gd` is the ONE answer to "what did the user just
really use". Three facts it encodes, each measured on 4.7.2:

1. **Emulated events are ghosts.** Every event the engine synthesises for
   the other device carries `device == InputEvent.DEVICE_ID_EMULATION`
   (-1). `PointerLaw.is_ghost(event)` is that test, and it is the only
   place the constant is compared.
2. **A ghost is a shadow, not a gesture.** A handler that acts on both
   devices acts TWICE on one gesture: a drag scrolled twice, a finger
   mid-scroll emitted a phantom hover and popped a tooltip, a hold fired
   while the finger was still travelling.
3. **`emulate_touch_from_mouse` is OFF** (`project.godot`,
   `input_devices`). It was ON, and that is why a mouse could drive a
   touch-only affordance while a real finger could not: every touch path
   was written against emulation and never saw the device it claimed to
   serve. With it off, `InputEventScreenTouch`/`ScreenDrag` are the real
   finger and `InputEventMouseButton`/`MouseMotion` are the real pointer,
   so a handler can honour both without guessing which one it got.

The four consumers, all routed through the law:

| Surface | File | What it owns |
|---|---|---|
| Drag scroll | `ui/components/drag_scroll.gd` | finger drag (ScreenDrag), mouse drag (motion + left button), ghost swallow so `ScrollContainer`'s own drag cannot double-apply |
| Slot drag | `ui/components/slot_drag.gd` | press -> slop -> drag -> drop-at-release, for skill / consumable / bag slots |
| Hold to inspect, hold to act | `ui/components/secondary_gesture.gd` | a press that does NOT travel; past `DRAG_SLOP` the timer cancels |
| Hover tooltip | `ui/components/tooltip_manager.gd` | the pointer path is gated by `pointer_is_mouse()`, which a real event outranks the hardware probe |

`TooltipManager._input` is also where `PointerLaw.note(event)` runs: it is
an autoload and sees every event, so `last_is_finger()` is always the
newest REAL input, never a ghost.

Three laws follow, and `test_input_parity.gd` holds them:

- **One gesture, one driver.** The real event drives; its ghost is
  swallowed (`accept_event()`), never handled.
- **The release point decides a drop.** A drag resolves its target at the
  RELEASE position, so a finger whose press belongs to one control still
  lands where it was lifted. A release outside every slot cancels
  (`dropped(from, -1)`), never a silent move to slot 0.
- **A tap is not a drag.** Under `DRAG_SLOP` (12px) nothing starts, so a
  shaky tap stays the control's own gesture (select / use / clear).

A slot's drag is also its "filled" test: `can_drag` answers false for an
empty slot, so the press is left to the slot's own handler and an empty
slot still selects/uses on a tap.

## 3k. Inspect: one gesture per mode, one surface

The inspect surface was **built and never wired**: `TooltipManager` had five
complete builders (item / ability / NPC / player / quest) and zero call sites,
so no player could read an item's stats or an ability's cost -- in either
mode. `InteractionLayer.should_show_tooltips()` (also dead) answered
`platform == DESKTOP`, and its platform probe classed every web client as
mobile, so a desktop browser would have answered "no tooltips" anyway.

The law now:

- **The gesture is per mode, the surface is shared.** `TooltipManager.attach(control, provider, "item")` installs hover where a pointer can hover and long-press where there is a finger; both end in the same `show_*()`. One call shape means a new slot cannot ship desktop-only.
- **"Can it hover?" is a hardware question, not a platform one.** The web build runs on phones and on desktops with a mouse. `pointer_is_mouse()` is the one probe (InputManager's mode first, then `is_touchscreen_available()`); `InteractionLayer` no longer answers it.
- **A tap stays the slot's gesture.** A short touch cancels the long-press timer, so select/use keeps working; only a held touch inspects.
- **Anchor to the control, never to the pointer.** The panel is placed next to its owner (`at_owner` used to be accepted and ignored), because on a phone there is no mouse to follow and the panel would land under the finger.
- **A long-pressed tooltip needs a way out.** A touch outside the owner dismisses it; a touch on the owner does not.
- **The content is announced.** The panel is drawn over the world and never focused, so `attach` sends name + description to `A11yService`.

`test_tooltip_surface` holds the gesture matrix (hover in/out, long press,
short tap, outside dismiss), the anchoring, and that `inventory_ui` and
`action_bar` actually call `attach`. `Item.tooltip_data()` is the single
item -> tooltip projection so two call sites cannot disagree on key names.

### 3k.1 Secondary actions: inspect beats action

A right click was the only way to reach six affordances (clear a skill slot,
clear a quick-access slot, use an inventory item, the party-member menu, the
target menu, the minimap context menu). Touch has no right button.

`SecondaryGesture.attach(control, handler)` arms both: right click fires
immediately, a 0.5s hold fires the same handler with the press position. A
short tap cancels the hold, so the control's own gesture (select / target /
drag) is untouched.

The one conflict is a control that is BOTH inspectable and has a secondary
action -- a skill slot: hold to read, right click to clear. The rule is
**inspect beats action**: when a control carries a tooltip provider the hold
is left to the tooltip, and the secondary action is offered as a button
INSIDE the panel:

```gdscript
TooltipManager.attach(slot, provider, "ability",
        {"label": "Clear slot", "callable": func() -> void: _clear_slot(i)})
```

So the destructive verb never shares a gesture with inspection, and touch
still reaches it. `ActionMenu`'s own long-press timer is retired: a menu does
not own the gesture that opens it (a menu-local timer reopens the menu on any
held touch); the control that owns the affordance arms it.

### 3k.2 Wheel-only affordances

Minimap zoom: the wheel is a shortcut for `ZoomSlider`, which is the touch
control -- no new gesture needed. Chat scrollback: a `RichTextLabel` does not
drag, so the history answers `InputEventScreenDrag` by driving its own
`get_v_scroll_bar()`; leaving the bottom turns `scroll_following` off (new
lines must not yank the view) and dragging back to the bottom turns it on.

`test_input_parity` holds all of it, including the drift gate: a `.gd` under
`res://ui` that branches on `MOUSE_BUTTON_RIGHT` without a touch path fails,
and every inspectable control must call `TooltipManager.attach`.

## 3j. Modals: one veil, one door, focus comes back

`UIStyles.scrim()` is the veil (one alpha token, a high-contrast gain). The
door is `InteractionModal`, which exists because the native
`AcceptDialog`/`ConfirmationDialog` close buttons never receive touches in the
embedded web canvas -- round 9's Add Friend dialog was unclosable and the only
way out was to exit the game.

Touch was fixed there. The keyboard and the reader were not:

| Was | Now |
|---|---|
| the X was `FOCUS_NONE` | focusable -- it is the only way out, so Tab must reach it |
| the X read as "X" | named "Close dialog" |
| the input's only label was its placeholder | named "Player name" (a placeholder vanishes on the first keystroke) |
| nothing said on open | `A11yService.announce(title. body, ASSERTIVE)` -- a modal is put OVER the page, never navigated to, so its name alone is never read |
| focus stayed on the page underneath | focus moves into the dialog (the field, else the primary action) and returns to the opener on close |

`test_interaction_modal` holds all of it, including that closing gives focus
back to the exact control that opened the dialog.

### The last native popups: a picker is a modal too

Thirteen `AcceptDialog`/`ConfirmationDialog` sites in seven files survived the
round-9 fix because they were not `show title, body, OK` -- they were *pickers*
and *menus* (deposit an item, pick a title, equip from the bag, choose a
colour). They were reachable by mouse on desktop and dead on web touch.

`InteractionModal.show_content(host, title, body, body_builder, confirm_text,
with_cancel, show_input, on_confirm)` is the door for them: `body_builder` gets
a `VBoxContainer` (and the modal) and fills it with the rows the dialog is for.
An empty `confirm_text` hides OK, `with_cancel = false` hides Cancel, and the X
always closes -- so a menu with no OK is never a dead end.

| Was | Now |
|---|---|
| a list + `selected_idx`/`get_selected_items()` + OK | one row per choice; the row IS the action, and the dialog closes on it |
| `dialog_text` used as a prompt label (no field at all) | `show_input` -- a real `LineEdit` with an accessible name |
| `await dialog.confirmed` / `queue_free()` in two handlers | one `on_confirm` callable; `close_modal()` owns the teardown |
| focus stayed on the page | focus goes to the first row of the content, and back to the opener on close |

The two-step picker was also a live bug: `selected_idx` was assigned *inside* a
lambda, and a GDScript lambda captures locals **by value**, so the OK handler
always read `-1` and every vault deposit answered "No item selected". A row per
action has no index to capture.

`test_interaction_modal` now covers the content door (a row is the focus stop,
no OK/Cancel is drawn, the X still closes, focus returns) and fails if
`AcceptDialog.new(`/`ConfirmationDialog.new(` reappears anywhere under `ui/`.

**The law:** a dialog the player must answer is an `InteractionModal`. Native
`AcceptDialog`/`ConfirmationDialog` are not used in this project at all -- not
for confirms, not for prompts, not for pickers.

### The veil is the screen; the door is a themed button

Two defects the exit question exposed, because it was a *copy* of the modal
rather than the modal: `MenuManager._show_exit_confirm()` built its own dim,
centre, box, title and buttons.

| Was | Now |
|---|---|
| the modal joined the HOST CONTROL, so a 300 px panel left the world bright and clickable around the question | `show_content` joins the nearest `CanvasLayer` above the host (`_layer_for`) -- the veil is the screen, wherever it was opened from |
| the exit question had no X, no announcement, no focus, and was not on the back-gesture stack | it IS the modal: named `ExitConfirm` on the interaction stack, so back/ESC dismisses it |
| plain `Button`s for "Keep Playing"/"Exit" | `PrimaryButton`, `GhostButton` for Cancel, and `DangerButton` when the verb destroys something (`destructive` flag: Remove Friend, Leave Guild, Clear Waypoints, Exit) |

`test_interaction_modal` proves the veil covers the screen from a small panel
(the negative control re-inherits the panel's 300x200 rect and fails three
legs) and that the three button variations are set; `test_menu_back_stack`
proves the exit question is the shared modal, on the stack, with a danger door,
and that a second back dismisses it. A one-veil gate fails if `UIStyles.scrim()`
is used anywhere but the panel backdrop, the modal, and the style factory.

### The touch HUD yield: one predicate, no heartbeat

The virtual joystick must not draw over, or capture input from, anything the
player opened. Every panel open disarms it and every panel close re-arms it.

The disarm was decided from **one stack** (`_open_panels`), but the UI has
two: menu panels, and the **interaction** stack the world map and the modals
register on. Opening the world map (an interaction) and then closing any panel
re-armed the joystick underneath the map. The map worked around that by
re-asserting the yield from `_process` twice a second, forever, while open.

`MenuManager.any_ui_open()` is the one predicate -- a panel on the stack OR a
live interaction. The Back button, `UIPanel.close()` and both `MenuManager`
disarm sites all ask it, so the map's single call at open holds and the
heartbeat is gone. `probe_touch_hud_yield` fails if a `_process` poll returns to
the map, and `test_menu_back_stack` proves with a recording node at
`/root/InputManager` that closing the last panel under an interaction leaves
the HUD yielded (negative control: reverting `UIPanel.close` to the panel count
fails that leg).

## 3i. Loading states: three doors, one law

"Loading" is not one screen. It is three shapes, and each was broken in a
different way:

| The wait | The door | What was wrong |
|---|---|---|
| the SCREEN is changing (menu -> world) | `LoadingUI` overlay, full-rect, threaded load with real progress | the ERROR state and its red status colour shipped with **no way in**; a failed transition fell through to the old scene with no explanation |
| the SCREEN is not changing (login, register) | `UIStyles.set_busy(button, true, "Signing in...")` | nothing at all: `LoginService.login()` is synchronous (password derivation + a rollup rebuild), so the click froze the frame with no feedback -- which is what makes people click twice |
| the PANEL is filling in (the world map paints 48 chunked rows) | a status line, `"Charting the world..."` | a flat blue square with no caption reads as "the map is broken", not "the map is drawing" |

Four rules follow, and `test_ui_loading` holds them:

- **A loop never starts under reduce motion.** A one-shot animation can be
  skipped; a spin cannot, so the spinner does not start at all and the status
  text and progress bar carry the state. (Same class as the party-frame pulse:
  the check is on the loop, not on the frame.)
- **A state change is applied in the same frame** (`_update_display()` from
  every `show_*`), because the overlay is shown from a handler that then
  blocks or awaits -- waiting for the next `_process` can be a second of stale
  text.
- **A state change is announced.** A modal overlay is never navigated to, so
  its name is never read: `A11yService.announce()` with one coalescing key
  (`"loading"`) so forty progress ticks are one line, ASSERTIVE for an error.
- **A failure has a way out.** `show_error(message, retry)` shows the error,
  hides the spinner, and offers a primary "Try again" that re-runs the
  transition. `GameManager` routes every load-failure branch through one door
  (`_direct_change_or_fail`), and `test_ui_loading` asserts there is exactly
  one `change_scene_to_file` call site left.
- **A hidden overlay never wins a pointer.** `hide_loading` sets
  `MOUSE_FILTER_IGNORE` on itself and its backdrop -- a stale full-rect STOP
  silently ate agent/HUD clicks (R36 probe).

`UIPanel.create_loading_indicator()` was deleted: it returned a static "..."
label with no callers and a comment claiming it was an animated spinner.

## 3h. The surface: every box comes from one file

After the button pass, 46 `StyleBoxFlat.new()` calls remained in `ui/` -- and
they were not one thing either:

| What it is | The factory |
|---|---|
| a panel (tooltip, dialogue, toast, combat-log popup, expanded menu) | `create_panel_style(bg, border, width, radius_step, pad_step)` |
| a dot, a tinted row, a bar trough drawn as a Panel, a map marker | `create_solid_style(colour, radius_step)` |
| a chip over the world | `create_overlay_button_style(accent, ...)` |
| a bar's trough and fill | the theme's `ProgressBar` pair |
| a high-contrast panel | `create_high_contrast_panel_style(...)` |

Two shapes were being written as literals and are now rungs of their own:
`"none"` (0 px -- a slot, a row tint, a square preview) and `"round"`
(999 px -- the minimap circle, a joystick handle). A panel with 16 px of
padding around an 8 px dot is a blob, which is why a dot is not a panel.

**The bar was the biggest hole: eleven of fifteen were unstyled.** Four had
hand-built trough/fill pairs (boss HP, party HP, target cast, toast lifetime);
the other eleven -- breath, horde remaining, storm radius, target HP/MP, party
MP, achievement progress, the splash loader, `UIPanel.create_progress_bar` --
inherited Godot's stock grey/blue bar inside a themed panel, which is the
loudest "half prototype" tell in the HUD. Now:

- the theme owns `ProgressBar` background + fill (sm radius, no content
  margins -- a bar's height IS its padding), so an unstyled bar is already
  correct;
- `UIStyles.apply_bar_styles(bar, fill_colour, trough_colour)` states only what
  the bar MEANS. Green = health, blue = mana/breath/storm, red = boss HP and
  "clear the wave", gold = a cast in progress and achievement progress;
- `UIPanel.create_progress_bar` used to style the trough and leave the FILL to
  Godot's stock blue. It delegates now.

**`buff_bar`'s containers had a border and no background.** `StyleBoxFlat`
defaults `bg_color` to mid-grey, so the buff and debuff containers were opaque
grey boxes over the world. They are `create_panel_style(Color(0,0,0,0), success
/error, 1, "sm", "xs")` now: the border carries the meaning, the surface stays
transparent.

Gate: `test_ui_buttons` also fails any `StyleBoxFlat.new()` under `ui/` outside
the factory file (self-tested: a marked exemption is allowed, a reasonless one
is not), and asserts the theme styles both halves of a bar.

## 3g. Buttons: the five kinds, and the chip over the world

The theme knew five button kinds from the start (default, `PrimaryButton`,
`DangerButton`, `GhostButton`, `TabButton`) and the unstyled 170 inherited them
for free. What kept leaking was the door: a script built a `StyleBoxFlat` and
installed it on a `Button`, so "red means destructive" was a bg colour in one
file and a border in another.

The 14 remaining hand-built button styleboxes were **not** all drift. They were
two different things wearing one name:

| What it actually is | The one answer |
|---|---|
| a semantic kind (destructive, CTA, secondary, tab) | `theme_type_variation` |
| a HUD chip drawn ON the world (minimap toggle, menu-bar stop, tooltip action, context row) | `UIStyles.apply_overlay_button(btn, accent, border_width, radius_step, pad_step)` |

A chip is translucent so the world reads through, and it needs an accent border
to be findable; neither is a themed Button. `apply_overlay_button` installs all
four states from one stylebox and authors the alpha once (`overlay_alpha`, 0.9)
instead of 0.75 / 0.8 / 0.9 / 1.0 per widget. Its pressed state fills with the
accent, so a toggle reads as ON without a second stylebox -- the minimap layer
toggles previously filled with the layer colour while keeping the light text,
which was unreadable.

Converted: `minimap` (map button + layer toggles), `main_menu_bar` (three
top-bar stops + the expanded rows), `action_menu` (context rows),
`target_tooltip` (action chips), `admin_toolbar`, `boss_health_bar` (the
warning caption is a panel box, not a private stylebox). Semantics marked:
leave guild / leave party / disband / drop item / abandon quest are
`DangerButton`; the report CTA is `PrimaryButton`; menu rows are `GhostButton`.

`virtual_joystick` keeps its four hand-built styles on purpose: a circular
(radius 999) drag handle that follows the thumb is a touch target, not a
button, and it carries a `# ui-button-exempt: <reason>` marker.

`main_menu_bar._apply_high_contrast` rebuilt five styleboxes per button by hand
when high contrast was on. High contrast is a PALETTE, not a second style: the
block now re-runs the same factories with `high_contrast = true`.

Gate: `test_ui_buttons` fails any `add_theme_stylebox_override("normal"/"hover"/
"pressed")` in `ui/` that does not pass a factory (`UIStyles.create_*` /
`UIStyles.apply_*`) or carry a reasoned marker, and fails any
`theme_type_variation` string the theme does not register -- a typo there fails
silently at runtime, because the Control simply keeps the default look. The
scanner is self-tested (a synthetic hand-built stylebox is caught, a marked
one is not, a reasonless marker is still a violation).

## 3d. One veil, one alpha

The audit counted six dim alphas (0.3, 0.55, 0.6, 0.7, 0.8, 0.9). They were not
six answers to one question: three were a modal **scrim**, two were a dead
palette entry, one was a toast's progress **trough**, and two were **text
outlines**. Only the scrim was drift.

- `UIThemeData.scrim_alpha` (authored 0.6) is the one veil. `validate()`
  refuses `<= 0` (an invisible veil is a bug) and `> 1`.
- `UIStyles.scrim(weight = 1.0)` returns black at the authored alpha times the
  weight. A site that needs a softer one derives it -- `notification_toast`'s
  progress trough is `scrim(0.5)` = 0.30, exactly what it held before -- so a
  second dim level never gets authored.
- High contrast multiplies by `SCRIM_HIGH_CONTRAST_GAIN` (1.5): 0.6 -> 0.9, the
  value the retired `HIGH_CONTRAST_COLORS.background_overlay` held. That entry
  and its normal-mode twin (0.7) had **zero readers** and are deleted; a scrim
  is not a palette colour.
- Text outlines stay literals: a black outline at 0.9 is a contrast tool for
  text over the world, not a veil, and the gate's matcher says so by name.

The gate leg scans every `game/ui/**.gd` **and `game/core/**.gd`** for a
`Color(0, 0, 0, 0.x)` literal outside `ui_styles.gd`, skipping a line that
names an outline or shadow. The core half was added with the spacing sweep
(the gap scan already covered both roots); it found no offenders, and a
`Color(0, 0, 0, 0.55)` injected into a core service fails the leg by name, so
the wider scan is not vacuous. It
self-tests the matcher first (a synthetic `dim.color = Color(0, 0, 0, 0.55)`
must be caught; an outline must not be), so "0 offenders" cannot be a scan
that found nothing.

### The second dead toggle

`UIStyles.is_high_contrast_enabled()` read only `OS.has_feature(...)` while
`settings_panel` wrote the account setting -- the identical dead-write bug
section 5 documents for `reduce_motion`. It reads `PlayerConfig` now, and
`scrim()` is its first real caller.

## 3b. The chat dock (z-order and the "covers everything" complaint)

The chat was a 400x290 block pinned at the top-left with `z_index = 300` and
`visible = true`, so it covered the HUD and anything that loaded beside it.
It is now a **bottom-left dock with two states**:

- **Collapsed (default).** One 28 px bar at the bottom-left corner: `Chat |
  <latest message>`, with `Chat (N)` while unread lines accumulate. The body
  (tabs, history, input) is hidden, so the dock cannot cover the HUD.
- **Expanded.** The body appears above the bar at the same corner, still under
  menus (350) and panels (500) in the z-stack law.

Contract: Enter from anywhere in the HUD (`focus_input`) expands, Escape in
the input folds, a sent line folds, clicking the bar toggles. A collapsed
reply is not an unread message; only skipped *incoming* lines count. The bar
carries a speakable name (`Chat`) and a description with the unread count and
the latest line, and the preview is truncated to 44 characters with an
ellipsis so a wall of text cannot stretch it.

Gate: `test_chat_dock` (27 legs) asserts the default state, the slim height,
the bottom-left anchor, the preview/unread behaviour, Enter/Escape/submit,
truncation and the accessible name. Negative control: flipping the default
state to EXPANDED fails five legs.

## 4. What the theme does NOT do

- It does not replace `UIStyles.COLORS`. The palette stays one dict; the
  theme reads it. Two palettes would be the exact bug this PRD is about.
- It does not style in-world 3D UI (`Label3D`, projectors). Those are scene
  content, not Control surfaces.
- It does not change layout. Spacing tokens are for margins/padding that a
  panel already sets by hand; a full layout pass is a separate lane.
- It does not cover the web site (`src/`, `docs/`). That is the `a11y_tree`
  lane and its own design system.

## 5. The reduce-motion bug this closed

`settings_panel.gd` writes the account setting `reduce_motion`; nothing read
it. `UIStyles.is_reduce_motion_enabled()` consulted only
`OS.has_feature("reduce_motion")`, so a player who turned motion off still got
every tween. It now reads the account setting (OS feature still wins when
set). `create_accessible_tween` also stopped calling `set_parallel(true)` on
the reduce-motion branch -- that skips nothing, it only groups tweeners, so
"instant" still animated for the full duration. The tween now finishes on the
first frame and tags itself (`ui_reduce_motion`) so the behaviour is
observable.

## 6. Gate

`game/tests/test_ui_theme.gd`, registered in `scripts/godot_test_runner.sh`
DEFAULT_SET (and the fleet packs regenerated). It asserts:

- the schema defaults validate and the ladder climbs;
- a broken record is refused whole, not half-applied;
- every Button state (`normal`/`hover`/`pressed`/`disabled`/`focus`) is
  styled, and the radius/size come from the tokens;
- every documented variation is registered against its base type;
- a **bare** `Label`, `Button`, `Label`+`CaptionLabel` and
  `PanelContainer`+`CardPanel` inside the tree inherit the theme (asserted
  after a frame: before the tree enters, theme lookup reads the engine
  default and the leg would pass for the wrong reason);
- the player's reduce-motion toggle is honoured end to end.

Negative control performed 2026-12-01: reverting
`is_reduce_motion_enabled()` to the OS-only body fails three legs.

`game/tests/test_ui_buttons.gd` (also in DEFAULT_SET) is the button door: no
hand-built button stylebox in `ui/` without a factory or a reasoned
`ui-button-exempt` marker, and no `theme_type_variation` the theme does not
register. Negative control: the scan reported the five sibling lines of the
joystick's marked block before the marker was widened to cover a block, so a
clean run is not a vacuous one.
