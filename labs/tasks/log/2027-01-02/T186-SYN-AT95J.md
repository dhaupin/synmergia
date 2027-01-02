# T186-SYN-AT95J -- no price a sale will not pay, and no word broken to fit

Both findings are the ones T185-SYN-CW4Y2 named as "still ugly". One row, one PR.

## 1. The Sell line quoted a price the till never pays

T185 taught the Sell stop to refuse in the merchant's own words, but the info line
above it still read `Bound Boots -- 3 gold each (you have 1, total: 3)`: the shelf
stamps a refused ware with the price the ladder WOULD pay, and `sell_item` refuses,
so the pane promised coin the transaction never fetches. What the shop law actually
does is pay nothing, so the honest line quotes nothing:

```
taken   Bound Boots -- 3 gold each (you have 1, total: 3)     [Sell]
refused Bound Boots -- the merchant will not buy this ware (you have 1)   [Won't buy]
        note: Bound Boots is soulbound and cannot be sold
```

The split is the buy side's, in the direction the sale runs: the line says WHAT
(there is no sale, and how many you hold), the note says WHY in the law's own
sentence. A ware the merchant takes keeps the price it really pays -- the price is
withheld only where the transaction will not fetch it.

## 2. A word wider than the card was character-trimmed

T185's cut spent whole words and appended the ellipsis in the text, but its
fallback for "no word fits" was a character trim of the whole sentence -- a
fragment of a word, the exact thing the cut exists to prevent. The law is now
"a word is never broken, neither trimmed nor wrapped":

- A word wider than the card's own LINE is not admitted at all, so the cut stops
  BEFORE it (`Masters of...`, the wide word neither drawn nor split across lines).
- If the FIRST word is that wide, nothing fits, and the card says so with the
  ellipsis alone (`...`) rather than a fragment.
- Every ordinary sentence behaves as before: whole words, `...`, inside the card's
  lines.

The engine would otherwise break such a word across two lines (`AUTOWRAP_WORD_SMART`),
which is a mid-word break drawn, not hidden -- so the guard is on the WORD, not on
the trim.

## Receipts

- `test_shop_pane` **57 passed** (4 new S legs): a taken ware quotes the price it
  pays; a refused sale quotes no price; the refused line still names the ware and
  how many are held; the refused line says there is no sale while the note says why.
  Negative control: stubbing the branch back to `if false` fails two of them with
  the old sentence in the detail (`line='Bound Boots -- 3 gold each ...'`).
- `test_character_select_fit` **30 passed** (3 new legs): a word wider than the
  card shows `...` alone; a wide word later in the sentence stops the cut before it
  (`Masters of...`); no part of the wide word is drawn. Negative control: stubbing
  the word-width guard to `if false` fails all three with the wide word drawn.
- `test_character_panel_readability` 45, `test_lobby_select_panel` 103,
  `test_vendor_shop` 23, `test_shop_door` 26 -- green.
- `scripts/probe_ui_screens.sh` at **1280x720 and 800x450**: FINDINGS 0, checks=12
  fails=0 at both, `02b_class_strip` reading the same 78-char whole-word cut.

## Still ugly

- The `...`-alone card is honest but says nothing; a card that narrow should be
  widened instead. No authored class reaches it.
- The Sell info line does not say the merchant's price for a ware it refuses at a
  HIGHER quantity (the ladder can pay less per unit as the stack grows) -- the
  refusal is at the stepper's quantity, so the pane agrees with the till, but the
  per-unit price of a taken row is still the qty-1 number in the "each" clause.
