# Total HP-loss budgets

Imported Apparition (`BoardGame:BGGhostly`) limits total HP loss to one this turn;
Wraith Form uses one per round. Python `_lose_player_hp`, `SET_HP_LOSS_CAP`, and
`CLEAR_HP_LOSS_CAP` implement this as a remaining budget, including HP already
lost during the current turn. Fresh physical-card verification remains pending.
No Java source was consulted.

`HpLossCap` is a typed Power policy. It records an HP limit, current-turn prior
loss accounting, repeated-application behavior, scope until the next player
turn, and protection against damage and direct HP loss. Such a Power uses the
`:next_turn` duration; the shared turn-reset path removes it before opening draw
callbacks. A later renewal is a fresh application after the new turn's loss
counter resets. Reapplying while protected cannot refill the remaining budget.

Actors expose `hp_lost_this_turn` and nullable `hp_loss_cap_remaining`. Nil means
unrestricted, while zero means no further HP loss is allowed. Damage consumes
Block normally before checking its remaining HP-loss budget. The same atomic
HP-loss operation handles unblocked damage and direct loss, updates actual loss
immediately, and leaves healing unable to refund the budget. Thus batched effects
and repeated hits cannot each spend a stale allowance. Combat history and
trigger events still record only actual positive loss.

A first application subtracts prior actual HP loss from its limit; healing since
that loss does not change the result. The current cap remains authoritative
while active, even if another capped source is applied. Source removal clears
the budget when no capped source remains; next-turn expiry removes all such
short-lived sources. These rules and numerical units are represented in the
Power mechanics and codec without introducing content-ID dispatch or a schema
version bump.

The shared HP fixture generator checks 96 actual Python sequences with limits
one/three, prior loss, Block, damage, direct loss, healing, reapplication, and a
reset boundary before draws. Native tests also cover simultaneous resource
batches, repeated enemy hits, actual-loss event counts, previews, resource reads,
expiry and worker round trips. The source's other HP-loss-prevention mechanisms
and timed multi-round renewal are separate mechanics.
