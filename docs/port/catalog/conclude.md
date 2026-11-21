# Conclude

`Spire.Content.BoardGame.Cards.Conclude` defines cost-1 Watcher uncommon Attacks:
choose one occupied enemy row, deal two / three separate hits of base damage 1
to that row including the living Boss, then apply Conclusion to prevent more
ordinary card plays this turn. The chosen row is scoped once, and the entire
attack uses one shared hit group. Strength, Wrath and passive bonuses apply per
hit; Weak and Vulnerable are consumed once for the attack. Dead members receive
no further hits; other rows are never substituted for them.

The definition composes `ChooseEnemy`, a row selector, ordinary hits and
Conclusion application. No new interpreter operation is needed. Payment
precedes the choice; the played copy remains outside hand/discard while its
body is pending. Conclusion applies only after the hits. If they finish combat,
the existing immediate-victory guard skips the remaining Power application,
while card lifecycle cleanup still moves the physical copy to discard.

## Sources and verification

Python `cards/conclude.py` and inspected pinned `cards/BGPurple/BGConclude.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, damage, hit counts,
kind and post-hit play denial. The mod applies every hit to all enemies. The
repository's `known_gameplay_gaps.json` records a printed-card correction:
one area symbol selects one row and the following separate hits reuse it,
always including the Boss. Python and Elixir follow that recorded correction.
This conversion has not independently inspected the physical card again.
Shared row/Boss and multi-hit rules follow rulebook v2.30 p.14.

`scripts.port_conclude_fixtures` captures 192 actual Python scenarios across
both variants, all stances, four Strength/Weak/Vulnerable combinations, Block
0/3, Energy 0/1 and two seeds. Both available row choices include a shared
Boss. Tests compare every legal target and resulting HP/Block/statuses, cost,
piles, Conclusion and RNG, plus exact previews and serialized continuation.
Nonlethal fixture HP isolates hit-group parity from defeat-token corrections.

Native tests cover a lethal member alongside surviving row members and Boss,
Wrath plus Simmering Fury, once-only status consumption, no cross-row
retargeting, exact hit facts, restriction after the final hit and immediate
victory with cleanup. Printed knowledge from the repository is distinguished
from fresh official-source checks. Conclusion's Java/Python expiry distinction,
card-play budgets, forced/autoplay, multiplayer and broader terminal cleanup
remain subject to their separate coverage and limitations. No training or
learned transfer is claimed.
