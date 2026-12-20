# T015-SYN-CE3C0 -- Admin Dashboard remaining tabs review

Task key: T015-SYN-CE3C0

This pass captures and checks the remaining Admin Dashboard tabs -- Players,
Restrictions, Stats and Settings -- at 1280x720 in the Freebuff preview, after
the T014 toolbar fix that made the dashboard open correctly.

## What changed

- `game/ui/admin/admin_dashboard.gd`: the Stats tab's "Refresh Stats" button
  now sets `size_flags_horizontal = Control.SIZE_SHRINK_BEGIN`. It used to
  stretch across the whole panel as a wide empty bar while every other tab's
  action hugged its label; now it sits left aligned like Lookup/Refresh/Unmute
  All.

## Preview check (1280x720)

Captured and inspected at 1280x720 (local untracked artifacts under
`artifacts/ui_pass_round121/`):

- Players (`16_admin_players_1280.png`): Refresh plus the full-width search
  field, the player list row, and Lookup/Mute/Kick/Restrict action row all fit
  at the tap floor.
- Restrictions (`17_admin_restrictions_1280.png`): View All Restrictions,
  the Active Restrictions report and the Unmute All footer fit with no spill.
- Stats (`18_admin_stats_1280.png`): Service Statistics report fits; the
  Refresh Stats button is now left aligned and hugs its label after the fix.
- Settings (`19_admin_settings_1280.png`): both section captions and the five
  full-width checkbox rows fit at the tap floor with room to spare.

The preview used a temporary local visibility flag to show the admin toolbar
for a non-admin offline profile; it was reverted before the final export and is
not part of this change.

## Checks

- `test_net_lobby_admin_panel`: PASS
- `test_admin_catalog`: PASS

Not run: full `--all`.
