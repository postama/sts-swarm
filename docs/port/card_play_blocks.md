# Power-based card-play restrictions and end-turn expiry

Power definitions expose `blocks_card_play` and `expires_after_end_turn` as
strict booleans in their mechanics and worker payloads. Any active blocking
Power on a player prevents new ordinary card plays, including zero-cost cards.
The same gate controls legal actions, execution and previews. Different groups
combine; removing one does not bypass another. Identity supplies grouping only.
Owner scope is explicit; an enemy's restriction does not block the player.

Applying a restriction during a printed body does not interrupt that body's
remaining effects, pending selections, cleanup or reactions. Those use ordinary
rule continuations. End turn remains a legal combat action.

Temporary Powers remain active until queued end-turn abilities and their
choices/descendants finish, including the shared Wrath end-damage boundary.
Then the owner’s complete temporary stack groups are removed through ordinary
`PowerChange`, unregistering their future triggers, before discard choices and
enemy actions. Persistent Powers remain. This automatic expiry emits the same
removal consequences as explicit removal, with `reason: end_turn_expiry`.
It does not move physical card copies or implement end-of-combat cleanup.

## Evidence and limits

Python `PowerDefinition.blocks_card_play`, ordinary `legal_actions` and
`_trigger(END_TURN)` expiry are the reference. Sixteen Python checkpoints cover
both flags independently and stacks 0/1/2/3, including a final stack-scaled
end-turn Energy gain before removal. The enemy phase is paused solely to
capture cleanup. Native tests verify owner/group scope, removal, rejected
plays/previews, an in-progress card applying its own restriction, nested
end-turn selection, retained survivors, serialized continuation, exact numeric
consequences and chance-aware preview.

The imported Meditate description explicitly prevents further plays that turn.
Pinned Java `BGConclusionPower` denies cards at amount <=0 and removes itself
at the next turn's start; Python represents that denial as one blocking stack
and removes it after end-turn callbacks. This shared port follows Python's
explicit lifetime. Its Elixir timing waits for the complete selectable end-turn
window rather than expiring each Power immediately after its callback in
Python's fixed iteration order. Rulebook v2.30 p.12 supplies selectable end-turn
ability order; it does not independently verify every temporary-Power expiry
edge case. These timing distinctions are recorded, not presented as full
Java/Python replay parity or printed-card verification.

Shared [card-play budgets](play_budgets.md) and [free play](autoplay.md) now have
separate evidence. Selective card restrictions, other forced-play lifecycles,
free-play counters and other expiry boundaries remain unported. The Conclusion
Power entity and Meditate card have [separate](catalog/conclusion_power.md)
[conversion evidence](catalog/meditate.md).
