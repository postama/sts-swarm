# Foresight Power

`Spire.Content.BoardGame.Powers.Foresight` groups applications under
`BGForesightPower`. At its owner's explicit before-draw event, queue Scry equal
to current stacks. Application grants no immediate inspection. Stack amounts
are captured through normal Power binding when the event queues; later stack
changes or removal do not rewrite that queued body. No maximum or per-turn
usage limit is invented beyond the owner's once-per-turn timing event.

Python `powers/foresight.py`, imported Foresight localization and inspected
pinned `powers/BGForesightPower.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` support stack-scaled start inspection.
The imported card explicitly specifies before drawing. Java's comment notes
that Scry should fully finish before the die roll. Python's `TURN_START`
executes before its normal draw; Elixir uses the separate shared
`turn_start_before_draw` event so ordinary start abilities retain printed
after-draw/roll timing. A fresh independent printed-card check remains pending.
Shared Scry follows rulebook v2.30 p.24; generic start timing follows p.12.

`scripts.port_foresight_power_fixtures` captures 48 actual Python callbacks
over requested stacks 0/1/2/3/4/99, empty/short/long piles and two seeds,
enumerating all inspected discard subsets. Comparison covers callback reveal,
choices, piles, stack state and RNG, not complete Python/Elixir turn timing.
Native tests verify registration, owner/event restrictions, no immediate Scry,
captured quantities surviving additions/removal, previews, strict state/rule
exchange and name-independent mechanics.

A combat test applies Foresight and Demon Form. Only Foresight queues before
draw; its selected discard changes the upcoming hand. A preview draws kept
known cards then stops before an uninspected card, exposing neither its identity
nor the new die. Actual play completes the normal draw and roll, then queues
Demon Form in the ordinary start window. This verifies distinct structured
timings, not a shared generic start callback moved earlier for every Power.

The [playable Foresight card](foresight_card.md) has separate conversion evidence. Forced Weave play during
Scry, full multiplayer knowledge and end-of-combat cleanup remain unported.
Execution/representation coverage does not establish learned transfer.
