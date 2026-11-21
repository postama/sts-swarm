# Explicit Power stack limits

`Power.new/3` accepts an optional positive `max_stacks` count. Omitting it
preserves the existing unbounded behavior; no default 999 limit is invented.
`PowerChange` saturates additive applications at the declared maximum while
reporting the requested amount and the actual stack change separately. A zero
result removes an ordinary instance as before. A consumed
[play-budget](play_budgets.md) instance instead stays present at zero as a gate.
The ordinary trigger synchronization
binds the capped live stack count, while already queued bodies keep their
captured count. Existing partial-removal semantics are unchanged by this work.

The model-facing Power definition exposes the maximum as a typed literal
count or explicit null. Execution and representation use the same immutable
bound. Renaming a Power preserves that structure; changing a bound changes
the mechanics. Stack-group identity still does not select engine behavior.

Reference: Python `PowerDefinition.max_stacks` and additive `APPLY_POWER` in
the frozen engine. Like Water's Python definition and inspected pinned
`powers/BGLikeWaterPower.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` declare 999, motivating this shared
cap. That value is reference implementation behavior, not a verified printed
board-game stack limit. Individual entities must record their source and
any official-rule corrections independently.

64 actual Python applications compare caps 3/999, absent and existing stacks,
at-cap applications, small/large increments and two seeds. They verify stack
counts and RNG, not every other Power modifier or removal mode. Additional
tests check capped live triggers versus queued snapshots, preservation of
unbounded Powers, partial/full removal through the existing Elixir operation,
renaming, previews and strict worker exchange. Validation now checks every
Power instance before iterating triggers, so triggerless groups cannot bypass
definition/count/maximum validation.

Rule schema 19, trigger 20, card/catalog 23, enemy-pattern 18 and state 32
require the explicit maximum metadata. Decoders reject missing, zero,
non-count or non-literal maxima and instances above their cap. Combat envelope
4 embeds the versioned state/catalog; die-control 4 and action schemas are
unchanged because their own grammar does not contain Power definitions.
This is shared mechanics verification, not learned transfer or a completed
port of all Power behaviors.
