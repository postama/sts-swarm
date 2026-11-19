# Flex

Module: `Spire.Content.BoardGame.Cards.Flex`. Common Ironclad Skill, cost 0.
Gain 1 temporary Strength, losing the actual gained amount at end of turn.
The base Exhausts; the upgrade instead finishes in discard. The effect lasts
through multiple Attacks rather than being consumed by the next Attack.

The definition snapshots current Strength, applies ordinary capped gain, then
captures the actual positive difference and schedules one end-turn loss. No
expiration is installed if the cap prevented any gain. This uses shared typed
arithmetic, snapshots, conditions and deferred abilities; the engine has no
Flex-specific counter or dispatch branch.

Python `cards/flex.py` and its inspected temporary-Strength gain/end-turn
cleanup supply the lifecycle reference. Pinned Java `cards/BGRed/BGFlex.java`
and inspected `actions/GainTemporaryStrengthIfNotCappedAction.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` confirm cost, gain of one, cap-aware
loss amount, base Exhaust and its removal on upgrade. Java delegates expiration
to external `LoseStrengthPower`, whose implementation has not been independently
inspected. Independent printed-card verification remains pending. Rulebook
v2.30 p.24 confirms the Strength cap and per-hit Strength arithmetic.

`scripts.port_flex_fixtures` records 72 actual Python sequences across versions,
initial Strength 0/7/8, one/two Flex plays, zero/one/two Twin Strike plays and
zero/two later permanent Strength gain. Tests compare pre-expiration Strength,
actual temporary amount, Energy, enemy HP and physical discard/Exhaust piles,
then the Strength after Python's actual EndTurn. Comparisons cover expiration
resources, not complete EndTurn replay parity or runtime RNG coupling.

An Elixir combat test plays upgraded Flex at Strength 7, verifies both Twin
Strike hits receive the boost, resolves the serialized end-turn expiration
before the enemy acts, and verifies it does not expire again the following
turn. The expiry is an ordinary selectable end-turn ability under the shared
timing machinery; ordering interactions beyond these checks still require the
final source/rule audit. Exact play previews and definition/name invariance are
checked. Cross-combat resource/ability cleanup and unported modifiers remain
required shared work, not a reduction of completion scope.
