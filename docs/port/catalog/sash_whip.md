# Sash Whip

Module: `Spire.Content.BoardGame.Cards.SashWhip`. Uncommon Watcher Attack,
cost 1. Hit for 2, then apply 1 Weak (2 upgraded) if the player is in Calm.
Discard normally. The definition composes a hit, shared stance predicate and
ordinary capped Weak application, without a Sash Whip operation.

Python `cards/sash_whip.py` and inspected Java `BGPurple/BGSashWhip.java` plus
`actions/BGSashWhipAction.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on order, cost, amounts,
condition and upgrade. Java checks `BGCalm` in its action. Independent printed
card checks remain pending. Rulebook v2.30 p.12 supplies resolution before
triggered abilities, p.13 supplies immediate victory/dead token cleanup, and
pp.17/24 supply shared stance and modifier behavior.

288 actual Python plays span all stances, hit modifiers, target Weak 0/2/3,
Block and two seeds. Tests compare resources, HP, piles, RNG, previews and
definition/state exchange. Synthetic hit-triggered stance changes verify that
entering or leaving Calm cannot interrupt the current printed conditional.
Lethal hits do not reapply Weak to dead targets; fixtures preserve Python's
different raw post-lethal value and tests use the official expectation. A
Tranquility/Sash Whip sequence followed by a two-hit enemy action verifies the
conditional Weak's consequences. Renaming preserves mechanics. Immunities,
copy/replay and unported modifiers remain outside coverage; no learning is tested.
