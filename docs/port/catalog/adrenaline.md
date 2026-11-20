# Adrenaline

Module: `Spire.Content.BoardGame.Cards.Adrenaline`. Rare Silent Skill,
cost 0. Gain 1 Energy (2 upgraded), then draw 2 cards, then Exhaust during
cleanup. A draw restriction does not cancel the Energy grant or Exhaust.

Python `cards/adrenaline.py` and inspected Java `BGGreen/BGAdrenaline.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, effect order,
Energy upgrade, draw count, Exhaust and metadata. Independent printed-card
verification remains pending. Official rulebook v2.30 p.12 supplies printed
resolution before triggered abilities; p.24 supplies the Energy maximum of 6.
The definition composes ordinary Energy gain, draw and Exhaust cleanup without
adding any new engine operation.

16 actual Python plays compare resources, draw restrictions, reshuffles, piles,
RNG, previews and definition exchange. Additional tests near the Energy cap
inspect actual gain and a preview that exposes the deterministic Energy grant
before stopping at unknown draws. Changing hidden draw order and RNG seed leaves
that preview unchanged. A known-draw sequence plays Feel No Pain and Dark Embrace
first: both printed draws finish before the cleanup Exhaust queues one Block
reaction and one additional draw reaction. Pending states round-trip through the
codec, and mechanics remain invariant under renaming. Copy/replay behavior and
unported modifiers remain outside these checks; no learned transfer is claimed.
