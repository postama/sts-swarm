# Vigilance

Module: `Spire.Content.BoardGame.Cards.Vigilance`. Basic Watcher Skill,
cost 2 in both versions. Gain 2 Block (3 upgraded), then enter Calm, then
discard. Already being Calm ignores entry without cancelling Block or payment.

Python `cards/vigilance.py` and inspected Java `BGPurple/BGVigilance.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on costs, order, amounts
and upgrade. Python declares ANY_PLAYER Block, and the repository records that
as the printed target; Java marks teammate selection as a TODO. This conversion
preserves Python's implemented solo self-targeting scope. Multiplayer Block
selection remains unported, and the physical card was not independently checked.
Java's external `ChangeStanceAction` was not inspected. Shared timing, stance
and cap rules follow rulebook v2.30 pp.12/17/24.

The definition composes ordinary Block gain and a shared Calm transition.
144 actual Python cases vary all stances, Block 0/18/19/20, Energy 1/2/6,
both definitions and two seeds. Raw uncapped Python Block remains in fixtures
alongside official-cap expectations. Tests compare legal/rejected plays, effect
order, resources, change facts, zones, RNG, previews and exchange. A full combat
sequence plays Vigilance then Eruption: Wrath's end damage consumes one Block,
the enemy's hit consumes the remainder, and next turn resets Block. A synthetic
Block-triggered stance change waits for printed Calm entry, then receives the
ordinary Calm-exit Energy; a zero capped gain emits no such trigger. Names do
not affect mechanics. Multiplayer, passive modifiers and copy/replay remain
outside coverage; no learned generalization is claimed.
