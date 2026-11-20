# Rushdown Power

Module: `Spire.Content.BoardGame.Powers.Rushdown`, key `BGRushdownPower`.
The owner's first actual entry into Wrath each turn queues a draw equal to
the current Power stacks. Same-stance entry is ignored. Other stances and
other actors do not consume the limit. Draw restriction can prevent the draw
without restoring the already used trigger.

Python `powers/rushdown.py` and inspected pinned `powers/BGRushdownPower.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on stack scaling and the
once-per-turn limit. Java keeps a base amount while its active amount becomes
zero after triggering; additional stacks cannot refresh it that turn. The
Elixir definition uses shared owner-scoped `stance_changed`, a Wrath condition,
stack quantity and turn limit, without introducing another mutable counter.
Independent printed-card verification remains pending. Official rulebook
v2.30 pp.12/18 confirms that the draw waits for printed card text, specifically
including Tantrum's top-deck placement before Rushdown draws it.

36 actual Python callback sequences compare all starting stances, stacks
1/2/3, draw allowed/blocked, repeated Wrath entries, Calm exits and two seeds.
Each sequence has six stance requests. Comparison is after draining Elixir's
deferred abilities, not a claim of identical Python callback timing. Tests
compare resulting draws, resources and RNG, and round-trip queued state.
Additional tests verify owner scope, turn-limit reset, stack changes after
queueing, persistence of captured draws after leaving Wrath or removing the
Power, previews and mechanics invariance under renaming.

The Power key groups its stacks and installed triggers; it never selects engine
behavior. No codec change is needed. The [playable card](rushdown_card.md)
is converted separately; the concrete [Tantrum interaction](tantrum.md) has
its own verification. Copy/replay, passive modifiers and
end-of-combat cleanup remain outside this coverage; no learned transfer is claimed.
