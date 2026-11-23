# Permanent-deck properties in card definitions

Card definitions carry a boolean `purgeable` trait and an optional structured
`on_master_deck_remove` body. These preserve the Python definition fields needed
by Ascender's Bane and Parasite. `purgeable` is available to typed CardFilter
composition and immutable traits; the optional body retains ordinary typed
quantities, actor bindings and effect relationships. Definition mechanics and
trusted worker exchange preserve both fields on the existing development schema.

This is definition data only. There is no master deck, Merchant, Transform,
removal action, or Run transition in this port. Combat movement, Exhaust and
Ethereal do not consult `purgeable` and do not run the permanent-removal body.
A focused test checks that an unremovable definition still Exhausts normally
without triggering its two-HP permanent-removal penalty or consuming Block.

Source inspection of Python's card modules identifies Ascender's Bane as the
only board-game card with `purgeable=False` and Parasite as the only card with
`on_master_deck_remove_effects`. Python's removal transition filters the former
and resolves the latter after removing a physical master-deck copy. No Java
source was read. The named Curse definitions and combat behavior have separate
entity verification; future Run execution remains outside the current request.

Named Curse coverage uses the shared `scripts.port_status_card_fixtures` generator:

```sh
python -m scripts.port_status_card_fixtures --cards ascenders_bane --output elixir/test/fixtures/ascenders_bane.json
python -m scripts.port_status_card_fixtures --cards parasite --output elixir/test/fixtures/parasite.json
```

Each card has 72 actual Python cases for playability, draw, chosen Exhaust and
turn-end cleanup. The generator retains source removal/ethereal metadata.
Parasite's two-HP body is checked as an ordinary typed effect that bypasses
Block; this does not claim a native Run removal transition.
