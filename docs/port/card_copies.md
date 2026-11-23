# Free card copies

`Spire.CardCopy` plays an owned Attack or Skill through an independent,
simulation-local definition. Copies are free, inherit explicit X and retained
inputs, choose targets independently, use ordinary card modifiers and play
budgets, record their own completed-card facts, and cannot themselves be copied.
These are structured rule fields, not entity-name dispatch. Official rulebook
v2.30 p.19 establishes free separate copies, inherited X, independent targets
and modifiers, and the prohibition on copying copies.

The primitive leaves the original in its current zone. The
[multiplication wrapper](card_replays.md) holds the original aside and plays
copies first as p.19 requires. The ordinary source is an owned card, including an original held in `playing`.
`CardCopy.history` instead uses an immutable turn-history definition, including
another player's card or a nonphysical source. `HistoryCopy` selects the last
eligible definition at the copying player's current cost; see
[history and cost identity](card_history.md). The historical source need not be
in the copying player's zones. Active links preserve the history ID and nullable
physical source without changing original ownership.

Copies support nested choices and worker serialization. Their finish
continuation removes the temporary instance from gameplay zones even after
victory. Cached immutable definitions remain private to the simulation, while
active copy/source relationships are observable. Hidden draw sources stop
preview at a chance boundary before inspecting their definition. No Codec
development version changes are made.

## Unresolved cleanup question

Python's transient history-copy effect purges the virtual instance before
physical destination cleanup, so copying an Exhaust card produces no Exhaust
event or Feel No Pain reaction. The primitive currently preserves that source
convention. Rulebook p.19 calls each copy a separate card but does not explicitly
describe virtual Exhaust/discard cleanup. Whether each Exhaust copy should
trigger Feel No Pain has been raised for clarification; the current behavior
is not claimed as independently verified official behavior. The physical
original's eventual destination is not consumed by the copy.

## Verification

The shared `copy_play_fixtures` generator in
`scripts/port_card_policy_fixtures.py` runs the actual Python transient-copy
effect from a known singleton history checkpoint for 108 combinations of
definition flags, original destination, resources, modifiers, draw supply and
seed. It retains source Block beside the existing official Block-cap and
defeat-cleanup corrections. The same 108 fixtures also run through native history selection. Additional
copier-context cost corrections and nested ordering are covered separately.

Native coverage also checks fresh multi-enemy targets, nested Third Eye/Scry
worker exchange, inherited X/Retain inputs, non-manual play context, ordinary
play restrictions, no copying copies even with a permissive supplied filter,
hidden-source preview, unchanged state for rejected copies, and final-victory
cleanup. Exhaust cleanup coverage records the provisional source convention.

```sh
python -m scripts.port_card_policy_fixtures --copies --output elixir/test/fixtures/card_copies.json
cd elixir
mix test test/card_copy_test.exs
```
