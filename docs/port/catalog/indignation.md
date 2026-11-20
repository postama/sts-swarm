# Indignation

Module: `Spire.Content.BoardGame.Cards.Indignation`. Uncommon Watcher Skill,
cost 1 for both variants. If already in Wrath, choose an enemy and apply
1 Vulnerable; upgraded, choose a row and apply it to that row plus the Boss.
Otherwise enter Wrath without a target choice or Vulnerable. Discard after
the selected branch finishes. The definition composes shared stance conditions,
enemy decisions, status application, row selection and stance transitions.

Python `cards/indignation.py` and imported English localization support these
branches. Inspected Java `BGPurple/BGIndignation.java` and
`actions/BGIndignationAction.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` confirm cost, rarity, base targeting and
the Wrath/entry split. The upgraded action applies Vulnerable to every enemy,
which differs from the Python row choice. The existing
`known_gameplay_gaps.json` entry for this Java file records that the printed
upgrade uses the area symbol, meaning a chosen row and the Boss. Imported text
contains that symbol; official rulebook v2.30 p.14 defines its row-plus-Boss
meaning. This port carries forward that recorded printed-rule correction;
it does not claim a new independent physical-card inspection. Shared payment,
printed decisions, delayed abilities, stance arithmetic and caps follow
rulebook pp.12/17/24. Java's external stance/target-screen implementations were
not independently inspected.

180 actual Python play cases cover all stances, Energy 0/1/6, both variants,
two row layouts, Boss absent/present, defeated members, Vulnerable 0/2/3 and
two seeds. They enumerate and verify every one of 456 legal subsequent target
outcomes, including canonical row representatives. Tests compare affordability,
conditional choices, resources, stance changes, card locations, RNG, previews
and serialized waiting states. Fixtures retain uncapped Python Vulnerable
separately and compare official capped results. While a decision is pending,
the card is outside hand/discard in both implementations; Elixir represents
that explicitly as the playing zone with a frozen cleanup continuation.
These comparisons do not establish full Python observation/schema equivalence.

A full two-copy turn enters Wrath, selects a target with the second copy,
and follows with Flying Sleeves. Both hits receive Wrath and Vulnerable,
then consume Vulnerable once; the upgraded Boss token remains untouched by
an attack against the other row member. Wrath still causes the ordinary
end-turn damage. A debuff-triggered Calm transition waits for target selection
and cleanup, then cannot run the already rejected Wrath-entry branch. At the
Vulnerable cap, no gained-token fact triggers that ability. Definition round
trips and renaming preserve the condition, choice scope and typed quantities.
No new simulator grammar is required beyond the preceding enemy-choice port.

Encounter topology remains caller-provided, using the shared occupied-row
choice policy. Copy/replay, passive modifiers, multiplayer and end-of-combat
cleanup remain outside this coverage. No learned transfer is claimed.
