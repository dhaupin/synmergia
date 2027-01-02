# T185-SYN-CW4Y2 -- a refused sale says why, and a long class description cuts at a word

## The findings

1. **The Sell tab was the Buy tab one round behind.** A merchant that will not take
   a ware back was a LIT `Sell` that failed at the till with a sentence the pane
   never showed. The live case is a soulbound ware: it sits in the bag, the store
   buys its category, `get_sellable_items` lists it with a price, and the press
   refused `Bound Boots is soulbound and cannot be sold`. Nothing said so first.
2. **The compact class card cut a long description mid-word** (the round-119 frame
   read `... of time itself - slowin...`). The dress had moved to
   `OVERRUN_TRIM_WORD_ELLIPSIS` + `max_lines_visible`, which hides the tail behind
   an engine flag: no receipt can read what the engine kept, and the frame was the
   only witness that the cut landed inside a word.

## What changed

- `VendorService.sell_refusal(player_id, offering, npc_data, item, qty)` is the ONE
  sell law: soulbound, the quantity owned, the bought categories, the price ladder.
  `get_sellable_items` stamps each row with it (`row.refusal`), `sell_item` asks it
  instead of keeping a second copy, and `ShopUI._sell_refusal(entry)` asks it for
  the stepper's quantity -- so the shelf, the pane and the till cannot disagree
  (the invariant the buy side already keeps).
- The Sell stop greys on that sentence and reads `Won't buy` (tooltip + a11y carry
  the whole sentence); the note line states it; `_on_sell_pressed` refuses on the
  same words before the till is called. A soulbound ware is LISTED with its reason,
  not hidden -- the question a hero asks is "why can I not sell this?".
- `CharacterSelect._desc_clamped` cuts a description to the card's own lines at a
  WORD boundary and puts the ellipsis in the TEXT (`...`), so the label holds
  exactly what a reader sees. `_desc_width` reads the card's authored margin. The
  full sentence is kept on the label as `full_text` and restored when the card is
  dressed at its natural width.

## Receipts

- `test_shop_pane` S legs (6): the law refuses a soulbound ware and names it; the
  stop is greyed and says `Won't buy`; the note states the same sentence; the press
  moves neither purse nor bag; a ware the store takes agrees with the till.
  53 passed, 0 failed.
- `test_character_select_fit`: the legibility legs now grade the TEXT cut (no
  hidden tail, no mid-word cut) and a long 148-char description proves it --
  78 chars, `...`, whole word, 60.0 of 61.0 px. 27 passed, 0 failed.
- Negative control: stubbing `_desc_clamped` to `return full` fails three legs
  ("a long description is cut", "the cut wears an ellipsis", "the cut lands on a
  word boundary") and the strip's fit leg. Restored -> 27/27.
- The `ui` set: **261 passed, 1 failed** -- the one failure was
  `test_character_panel_readability`, which pinned the retired dress
  (`max_lines_visible == 3` + an overrun flag). Its legs now grade the text cut;
  the test passes 45/0, and through the runner.
- `test_lobby_select_panel` 103 passed (its three summary legs pinned T183's old
  one-line text; updated to the two-line law -- the regression #595 shipped into a
  test that no set runs, which is why CI never saw it).
- `test_vendor_shop` 23, `test_shop_door` 26, `test_shop_report_panel` 68,
  `test_shop_panel_lifecycle` 7 -- all green. Smoke 28/0.
- `scripts/probe_ui_screens.sh` at 1280x720 and 800x450: FINDINGS 0, checks=12
  fails=0, with the new leg `02b_class_strip: a long description is cut at a word,
  with an ellipsis` reading the same 78-char cut at both scales.

## Still ugly

- The Sell tab's info line does not quote the merchant's price per unit for a
  soulbound row (it reads a price the sale will not fetch). The refusal is on the
  note, so the pane is honest, but the line still says "3 gold each".
- A description whose first word is wider than the card falls back to a character
  trim (with the ellipsis); no authored class hits it.
