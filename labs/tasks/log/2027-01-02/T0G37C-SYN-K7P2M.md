# T0G37C-SYN-K7P2M -- the level door answers the role gate, not a constant

## The finding (proven with a live probe, not a guess)

`SecurityService.get_player_permission_level(player_id)` ignored its argument and
returned `GameConfig.Security.PLAYER_LEVEL`. With a GM-class body registered
(`entity_id`, `character_class = "gm_human"`), one boot answered:

```
PLAYER_LEVEL=0 ADMIN_LEVEL=100
pm.get_player_level(gm) = 100     # the role gate: admin
pm.is_admin(gm)         = true    # the role gate: admin
ss.get_player_permission_level(gm)     = 0    # the security service: "player"
ss.get_player_permission_level(nobody) = 0
```

Two consequences, both real:

- `PermissionManager.AuditEntry` stamps `admin_level` from that door, so EVERY
  admin action's durable audit row named a GM as a level-0 player. The one
  surface an investigator reads after an incident was stamped wrong.
- `AdminShell._has_permission` reads the same door as its fallback (`>= required_level`),
  so a level-100 command was refused for the only admin that exists today.

## The fix

The role gate owns the answer (`PermissionManager.is_gm`, which reads the class
through `CharacterData.is_gm_class`), and this door now asks it instead of
inventing a second, constant copy. Unknown or empty ids stay at PLAYER_LEVEL
(fail-closed, unchanged).

## The gate

`test_security_check_polarity` leg L9, four checks:

- the level door grades a GM-class seat at ADMIN (fails-first: 0 vs 100);
- the role gate still grades the same seat at ADMIN (no regression);
- the door does not over-grant a plain id (PLAYER stays PLAYER);
- `pm.execute_secured(gm, "probe_action")` then `pm.get_audit_log(5, gm)`
  stamps `admin_level` 100 (fails-first: `admin_level 0 ... rows=1`).

Negative control, measured with the constant restored: exactly those two legs
fail (`34 checks, 2 failed`), the two that cannot be fooled by a constant stay green.
