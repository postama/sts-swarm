# Mind Blast

Module: `Spire.Content.BoardGame.Cards.MindBlast`. Uncommon colorless Attack,
cost 2 in both versions. One hit deals damage equal to the number of cards
remaining in hand after the played copy leaves hand; upgraded adds 1 damage.
Every card kind counts. This is hand size, not the video-game draw-pile rule.
Ordinary discard cleanup follows the hit.

Python `cards/mind_blast.py` and inspected Java `BGColorless/BGMindBlast.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on direct-play hand-size
damage, cost and upgrade. Java's `applyPowers` subtracts the played copy when
it is still present in hand, then adds the upgrade bonus. It records an
unreproduced Omniscience/Mind Blast bug; virtual plays/replays remain outside
this entry's verified coverage. Independent printed-card verification remains
pending. Shared Strength, Block, Weak and Vulnerable rules follow rulebook
v2.30 p.24.

The definition composes the public hand-count resource, explicit count-to-damage
interpretation, numeric addition and one ordinary hit group. No dedicated
damage-equal-hand-size primitive is needed. An empty-hand base play still
declares one zero-base-damage hit; it differs from a zero-hit Flechettes group.
Strength can increase that hit, and attack-level status consumption still applies.

256 actual Python plays cover base/upgraded, mixed hands of 0/1/4/12 other
cards, Strength, Weak, Vulnerable, enemy Block and two seeds. Tests compare
legality, HP, Block, status consumption, Energy, piles, RNG, per-hit magnitude,
preview/execution equality and serialization. Additional tests play Master of
Strategy before two physical Mind Blasts: drawing increases their damage, then
the first copy leaving hand reduces the second copy's damage. Both versions
are rejected at 1 Energy. Mechanics are invariant under renaming. These checks
do not establish learned numerical generalization or cover unported modifiers.
