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
