# Shared stances

Authority: official rulebook v2.30 p.17, inspected from the local rulebook
copy documented in this directory. Neutral starts each combat with no bonuses.
Leaving Calm grants 2 Energy. Wrath adds 1 damage to every outgoing hit, and
ending the Player Turn in Wrath deals 1 damage to that player; Block prevents
that damage normally. Re-entering the current stance is ignored. Ordinary
Energy and Strength limits remain 6 and 8 (p.24); Wrath's bonus is separate
from the Strength resource and can coexist with 8 Strength.

`Stance` holds one shared table of numerical relationships. Execution, rule
exchange and public observations derive typed hit-bonus, exit-Energy and
end-turn-damage quantities from it. `StanceChange` composes with all existing
program structures. It grants exit Energy through the ordinary resolver,
updates the player's stance, then records a shared `stance_changed` fact and
turn counter. Same-stance attempts grant nothing and emit no change fact.
`Condition.stance_is` is an owner-bound predicate for definitions and reactions.
Player stances are explicit immutable state; enemies cannot own a stance.

Hit groups snapshot the stance bonus with their other attack-wide modifiers.
Wrath does not modify raw non-hit damage or multiply incoming hits. Its end
damage resolves once after end-turn abilities and their descendant reactions,
before ordinary hand discard. The current stance after those abilities decides
whether it applies. A serialized `wrath_end_pending` checkpoint preserves this
boundary; terminal defeat stops before discard. Combat setup resets Neutral
without treating that reset as an ordinary Calm exit.

Secondary references: Python `STANCE_RULES`, `CHANGE_STANCE`, `_outgoing_damage`
and `EndTurn`; inspected Java `stances/BGCalmStance.java` and
`stances/BGWrathStance.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`. The Java Wrath implementation also
consults Simmering Fury; its [Power](catalog/simmering_fury_power.md) now uses
the shared passive hit-bonus path. Full passive-modifier, stance
card and run/end-of-combat integration remains in the original port scope.

Fixtures compare 54 actual Python transitions (all stance pairs, Energy caps
and two seeds), 48 three-hit plays (including 8 Strength with Wrath, Weak and
Vulnerable), and 18 end-turn HP/Block checkpoints. These prove the compared
resources and transition RNG, not complete combat RNG or full-game parity.
Additional tests cover Metallicize before Wrath damage, end-window stance
changes, raw/incoming damage exclusions, lethal defeat before discard,
conditions/change facts, setup reset, previews, and strict serialization.
Observations expose typed stance relationships without RNG; decoders reject
altered arithmetic, missing player stances and enemy stance owners. This is
rule and representation verification, not evidence of learned understanding.
