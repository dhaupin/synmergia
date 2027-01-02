# T183-SYN-WFHQ9 -- a Buy the purse cannot cover says so, and the class strip's summary reads in two lines

Round 5 of the UX lane. Two findings #558 listed and left open, both fixed at the
place the player meets them.

## 1. The shop's greyed Buy

The pane already refused a trade past the purse (legs L/M of `test_shop_pane`)
and the note already stated the shortfall, but the STOP said nothing: a hero
holding 20 gold facing a 24-gold trade read a disabled button labelled "Buy" and
had to guess why. The press was the only way to learn, and the message it showed
was the row's `refusal` -- which is empty for a shortfall, so it said the generic
"that ware cannot be bought".

- `ShopUI._shortfall(entry)` is the number: `price * qty - balance`, and `0` when
  the purse covers it, when the pane has no purse to read (a staged frame claims
  nothing), or when the till refused for another reason (a level gate states its
  own sentence; the stop must not invent a number over it).
- `_apply_buy_state` puts it on the stop: `"Need %d more"`, with the till's whole
  sentence in the tooltip and the accessible description. Inside the purse the
  label is plain `"Buy"` again, and the button keeps its `BuyButton` name so a
  reader finds it by name, not by a label that now changes.
- `_on_buy_pressed` refuses with `_trade_refusal(entry)` -- the shortfall's own
  sentence -- instead of the row's empty `refusal`.

Measured on the shipped shelf, 20-gold purse, 328 rows:

```
11_shop: purse=20 rows=328 buyable-at-one=28 greyed-said=20
PASS 11_shop: the thin purse meets a ware it cannot pay    <said=20 unsaid=0>
PASS 11_shop: a greyed Buy states the shortfall's number   <said=20 unsaid=0>
PASS 11_shop: a greyed Buy does not fire                   <purse moved on 0 press(es)>
```

The "does not fire" leg calls the handler directly and reads the purse before and
after: the shortfall is refused at the press, not only at the till.

## 2. The class strip's summary, two lines

The bottom summary said one thing -- "Selected: Human Cleric" -- in a 28 px band.
The question it left open ("what do I get?") is answered on a second line, read
off the schema's own words (`CharacterClass.role_label` / `identity_verb`), so a
class that re-authors its lane moves the line with it:

```
Selected: Human Cleric
Role: Healer -- the heal lane
```

The band grew to 48 px (`offset_top -132`), and the audit measures the fit rather
than trusting it: `band=48.0 needs=43.0` at both scales.

## Receipts

`sh scripts/probe_ui_screens.sh` at **1280x720** and **800x450**:

```
02b_class_strip: a chosen class reads in two lines      <text='Selected: Human Cleric | Role: Healer -- the heal lane'>
02b_class_strip: the second line names the role and its lane
02b_class_strip: the summary's band holds both lines    <band=48.0 needs=43.0>
FINDINGS (0)   checks=11 fails=0
```

Headless: `test_shop_pane` 47 passed, `test_character_select_fit` 21 passed,
`test_vendor_shop` 23, `test_ui_buttons` 45.

**The negative control:** with the label forced back to `"Buy"`, the new leg
fails by name -- `FAIL: M the greyed stop states the shortfall's number
[text='Buy']` -- and the restored tree passes 47/47. A leg that cannot fail is
not a receipt.

## The key

`python3 scripts/task_ids.py next --lane ux --offline` answers `T163` (its store
still reads the retired `labs/TASKS.md` pointer), so the number is the store's
next free one and the nonce (`WFHQ9`) is the tool's. The row carries the `SYN`
lane token because this board is `labs/tasks/SYN.md` and the gate refuses a UX
key in the SYN file (`wrong-lane`).
