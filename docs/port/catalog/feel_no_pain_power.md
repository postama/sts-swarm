# Feel No Pain Power

Module: `Spire.Content.BoardGame.Powers.FeelNoPain`. Each card Exhausted by the
owner queues a gain of 1 Block per current Power stack. Multiple cards produce
separate reactions, even when moved simultaneously. Discarding is not Exhausting.
The queued body snapshots the stack count when its event occurs.

The executable secondary reference is the `POWER` in Python
`cards/feel_no_pain.py`. Imported English `BoardGame:BGFeelNoPain` localization
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` describes Block for each Exhaust.
Inspected `cards/BGRed/BGFeelNoPain.java` applies the external video-game
`FeelNoPainPower`; that external implementation was not inspected. Independent
printed verification remains pending. Rulebook v2.30 p.24 supplies the player
Block cap of 20; Python currently leaves these gains uncapped.

18 Python callback fixtures vary stacks 1/2/3, Exhaust counts 0/1/3 and initial
Block 0/19. They retain raw Python Block alongside corrected expectations.
Elixir tests move the copies as one batch, resolve separate deferred reactions,
and compare resources and physical zones. Further checks cover owner scope,
discard exclusion, removing the live Power without erasing a queued stack
snapshot, previews and rule/state exchange. Mechanics do not depend on the
Power's display key. This is callback parity, not complete combat replay or
evidence of learned transfer. End-of-combat cleanup remains unported.
