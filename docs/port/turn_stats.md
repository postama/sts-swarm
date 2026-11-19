# Turn counters as shared resources

`TurnStats` stores public per-actor counts for completed cards/Attacks/Skills/
Powers, manual discards, Exhausts, draws and individual hits. A multi-hit Attack
counts as one Attack and several hits. Cleanup discards and end-turn discards
do not count as manual discards. Discard actions are counted separately from
individual discarded cards. Draw counters reflect successful draws rather
than requested amounts.

The shared event window updates all its counter facts before matching abilities.
Printed card text still sees prior completed plays; its own play is counted
when the body and cleanup complete. A cleanup-triggered ability therefore sees
the newly completed play. Event-count quantities are summed with their actual
magnitude; hit events count individual hits rather than their damage amount.

`Quantity.turn_stat(actor, field)` exposes a typed numerical count that can
compose into effects, conditions and repetition/hit counts. It uses the same
state as execution and previews, with no card-name branch. Resetting a turn
clears these resources before opening draws and cannot overtake a pending
reaction or decision. State schema 13 serializes counters and rejects negative
or unrecognized fields.

Python's `cards_played_this_turn`, `attacks_played_this_turn` and
`cards_discarded_this_turn`, updated in actual play/discard paths, provide the
reference timing and scope. The official rulebook v2.30 p.12 supplies the shared
card lifecycle; individual cards' interpretations of a counter remain separately
sourced.

`scripts.port_turn_stats_fixtures` records 18 Python sequences across
0/1/2 Attacks, 0/1 Skills and 0/1/2 manual discards. Tests compare the three
reference counters. Additional behavioral tests verify multi-hit distinctions,
excluded cleanup/end-turn discards, prior-play reads, cleanup-window predicates,
actual draw counts, reset boundaries, previews and worker round trips.
These checks preserve meaningful model inputs, not evidence of learned transfer.

Combat-wide counters, full played-card history, virtual/copy/replay actions
and Shivs remain separate ports. Their lifecycle facts must be verified before
claiming those interactions supported.
