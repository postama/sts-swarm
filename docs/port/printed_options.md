# Printed branch choices

`ChooseOption` stores ordered alternative rule trees and a player owner. Its
public actions are zero-based branch indexes; the index selects an alternative,
not an entity ID that stands in for its mechanics. Every branch remains in the
structural representation with typed quantities, targets, conditions and order.
The chosen branch is printed text of the parent card, not a separately paid or
played card. It creates no additional card-play or Attack-play lifecycle fact.

Actor/card bindings, captured event amounts and play context bind recursively
through all branches. Existing nested choices, chance boundaries, continuations
and deferred abilities use the same interpreter. The parent remains in its
playing zone until the selected branch and following printed text finish. A
nested choice carries that completion snapshot through strict worker exchange.
Only a selected hidden draw crosses a chance boundary; unchosen branches do not
read hidden state or RNG. Codec development schema numbers remain unchanged.

Authority: official rulebook v2.30 p.12 requires printed effects top to bottom,
with abilities triggered by a card waiting until its text finishes and cleanup
following resolution. Python's `CHOOSE_CARD_OPTION` and `ChooseCardOption` supply
branch indexes and final resource outcomes, but prematurely place the parent
before option resolution. Final parity and corrected intermediate lifecycle are
therefore distinct verification claims. Catalog-specific printed checks remain
in the summary table.

`scripts.port_card_option_fixtures` is a shared parameterized harness for a
synthetic probe and actual named option cards. Its initial 24 scenarios verify
legal branch indexes, payment and final resources (with the existing official
Block-cap correction). Tests also cover nested target choices, serialized parent
continuations, one parent play, deferred Block abilities, invalid worker
snapshots and previews that do not inspect unselected hidden branches.

## Iron Wave: one Attack through option resolution

The actual Python upgraded Iron Wave cleans up its parent Attack before the
Spear/Shield choice. It consumes the player's Weak then; the option subsequently
applies hit arithmetic without the original Weak and leaves the target's
Vulnerable token. Official rulebook v2.30 pp.14 and 24 instead applies hit
modifiers and consumes their tokens for the complete Attack, including its
chosen printed branch. Elixir retains both tokens through the pending choice,
resolves one selected hit group, then consumes each once and emits one parent
Attack-play fact. For Strength two, Weak one and target Vulnerable one, Spear
deals four (not Python's eight), and both tokens are consumed.

The shared option fixture harness's `preserve_attack_modifiers` mode preserves
actual Python results as `python_after` beside separately classified expected
results. The corrected reference resolves the selected branch as the original
Attack's printed effects, with the original payment and target. This mode is
explicit and does not rewrite the frozen source or claim uncorrected parity.

## Standalone Snecko Eye reference options

The zero-cost unplayable Status-shaped source references now have standalone
bodies: Draw two, or gain one physical Daze on draw top. Their imported English
Versatility/Recklessness descriptions agree. These are definitions for composing
a choice, not a Snecko Eye Relic implementation or an additional playable deck
card. Their physical reference-card legality, draw, Exhaust and cleanup use the
same parameterized status fixtures as the other unplayable options.

The shared generator adds 144 status-lifecycle scenarios and 864 explicit
option-body scenarios across the two references, including empty, one-card and
three-card draw piles. Native Daze acquisition consumes an existing supplied
physical copy. The known insufficient-Daze rule question remains open.

These new Draw-two boundaries expose Python's early parent cleanup: resolving
a choice after its parent has already entered discard can reshuffle and redraw
the parent during the chosen body. Native resolution keeps the parent aside
until that text finishes, following the written pay/resolve/cleanup ordering.
The generator's explicit `--defer-parent-cleanup` mode runs the same source
choice transition with the parent temporarily held outside discard, then restores
its cleanup after the body. Raw Python hand/draw/discard/RNG outcomes remain
beside those corrected expectations, and tests require an actual divergence.
This correction is separate from random seed parity or Relic execution.

```sh
python -m scripts.port_status_card_fixtures --cards snecko_eye_draw_two_cards snecko_eye_gain_dazed --option-draw-sizes 0 1 3 --defer-parent-cleanup --output elixir/test/fixtures/snecko_options.json
```
