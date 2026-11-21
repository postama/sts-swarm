# Conclusion Power

`Spire.Content.BoardGame.Powers.Conclusion` groups applications under
`BGConclusionPower`, with no triggered body, a one-stack cap, card-play blocking
and end-turn expiry. Shared Power metadata and lifecycle supply all behavior.
The grouping key does not dispatch rules; renaming preserves mechanics.

Python `powers/conclusion.py` is the implemented reference. Pinned
`powers/BGConclusionPower.java` at `6001b5c26cca103085d9cf36eb44b5f405c52cb9`
denies all ordinary card plays at nonpositive amount and removes itself at the
next player's turn start. Its positive-amount card-play budget is a different
mode, not implemented by this Python definition or this entity port. Imported
Meditate text supplies “can't play additional cards this turn.” Its printed
card has not been independently checked here. Elixir follows Python's explicit
one-stack representation and expiry after end-turn abilities; Java's later
removal timing is preserved as a documented distinction.

`scripts.port_conclusion_power_fixtures` captures 12 actual Python sequences
varying initial/application amounts and optional full removal, comparing the one-stack cap,
zero-cost and paid legal plays, Energy and end-turn release. Enemy actions are
paused only to capture cleanup. Elixir tests also verify registration,
retained survivors, public definition semantics, identity-independent mechanics
and worker state/combat exchange. Budgeted play, forced/autoplay interactions,
multiplayer and complete end-of-combat cleanup remain outside this coverage.
