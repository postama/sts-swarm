# Halt

Module: `Spire.Content.BoardGame.Cards.Halt`. Common Watcher Skill, cost 0,
gain 1 Block, then gain another 1 Block if in Wrath (2 upgraded), then discard.
These are separate ordered grants, preserving their individual caps and
Block-gained facts rather than combining them into one total.

Python `cards/halt.py`, imported localization and inspected pinned
`BGPurple/BGHalt.java` plus `actions/BGHaltAction.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on costs, amounts and order.
Java selects its conditional grant before enqueueing both Block actions;
Elixir checks after the first printed grant, as Python does. Deferred abilities
cannot change stance between them. Java separately modifies both amounts
through passive Block modifiers; those broader modifiers remain unported.
Independent printed-card verification remains pending. Shared printed timing,
stance and Block-cap rules follow rulebook v2.30 pp.12/17/24.

144 actual Python plays compare both variants, all stances, Energy 0/1/6,
Block 0/18/19/20 and two seeds. They verify legal free play, resources, zones,
RNG, previews and worker exchange. Raw Python Block is retained beside official
cap corrections. Tests inspect both requested grants and count only positive
actual gains as reaction facts. A Block-triggered stance transition waits for
the complete printed condition and cleanup, so entering Wrath late cannot add
the bonus and leaving it late cannot remove it.

A full Crescendo/Halt/Body Slam turn verifies that Block becomes damage through
the shared typed resource read, with Wrath's hit bonus applied separately.
At end of turn, Block absorbs Wrath's damage before the enemy hit. Definition
round trips and renaming preserve mechanics. No new simulator grammar is
needed. Passive Block modifiers, copy/replay, multiplayer and end-of-combat
cleanup remain outside coverage; no learned transfer is claimed.
