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
