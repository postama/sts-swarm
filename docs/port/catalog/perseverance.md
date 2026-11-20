# Perseverance

Module: `Spire.Content.BoardGame.Cards.Perseverance`. Uncommon Watcher Skill,
cost 1, Retain. Gain 1 Block (2 upgraded), then gain 2 additional Block if the
physical copy was Retained last turn. The two grants remain separate and are
bounded independently by the ordinary Block cap. Discard normally after play.

Python `cards/perseverance.py` and inspected Java `BGPurple/BGPerseverance.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on direct-play costs,
Retain, grant order, amounts and upgrade. Java explicitly modifies the two
grants independently and records a Play Twice TODO. Python expects the retained
condition on each play of the physical copy, including replay; copy/replay
mechanics remain unported and must retain that behavior in the final audit.
Independent printed-card checks remain pending. Shared memory/timing and cap
rules follow rulebook v2.30 pp.12/18/24.

The definition composes a sequence of ordinary Block gain and a conditional
second gain from the existing played-copy memory snapshot. No entity-specific
Block resolver is added. 48 actual Python plays vary both definitions,
fresh/Retained memory, starting Block 0/16/17/18/19/20 and two seeds. Fixtures
keep raw uncapped Python Block alongside official-cap expectations. Tests
compare resources, piles, memory, RNG, previews and exchange. Separate gain
consequences and a synthetic observer verify event multiplicity at the cap.
Full combat tests Retain the card, play it next turn and use Body Slam afterward.
Other tests distinguish physical copies and clear memory before an ordinary
returned-card play. Renaming preserves mechanics. Dexterity and other passive
modifiers remain unported; future work must apply them to both grants rather
than collapse the sum. No learned transfer is established by these checks.
