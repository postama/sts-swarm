# Remaining card-play budgets

A Power can declare `restriction: PowerRestriction.card_play_budget(...)`.
Time Warp configures a one-count spend/minimum and Shiv spending exemption. Its runtime stack count means remaining
card plays. Every started ordinary or free physical-card play spends one from
each active budget on that owner, except cards tagged Shiv. At zero, the
instance stays present and prevents new card plays. An absent Power is distinct
from an exhausted allowance. Other owners' budgets and independent groups keep
separate counts; any zero group blocks even if another still has allowance.

The shared card-start path reserves the play before executing its body or
exposing a nested choice. That permits the last allowed card to finish all its
text while preventing its Scry-discarded Weave from using the same allowance.
Forced target choices themselves spend nothing until the card starts. Cleanup
does not spend again. Failed eligibility/payment checks do not start a play.
[Virtual Shiv actions](shivs.md) have a separate non-card lifecycle and spend
no card allowance; tagged physical cards exercise the source's spending exemption.

Explicit positive reapplication can restore the remaining count, using ordinary
replacement policy where declared. Zero application is still a no-op. A turn
reset does not restore a persistent allowance. Explicit removal clears a zero
instance; automatic expiry also clears it when the definition has the independent
`duration: :end_turn` policy. Zero instances install no future triggered abilities and provide
no passive hit bonus, while already queued snapshots keep their old bodies.
Validation accepts zero only for declared budget Powers.

The model-facing budget rule exposes `card_plays_remaining`, a typed one-count
spend and minimum allowance, card-start timing and the Shiv exemption. The
observed remaining count and execution consequences come from this same state
transition. The rule is neither an identity check nor an opaque numerical ID.

## Evidence and limits

Python `PowerDefinition.card_play_budget`, `_queued_card_playable`, ordinary
legal actions and `_play_card_effects` provide the implemented reference.
Pinned `BGTimeWarpPower.java` at `6001b5c26cca103085d9cf36eb44b5f405c52cb9`
denies plays at nonpositive allowance and exempts Shiv surrogate uses from its
decrement. Its external callbacks and independent printed Time Warp checks have
not been fully audited here. Python subtracts after its first printed segment
or pause; Elixir reserves at start. Their observable Scry allowance and completed
outcomes agree in covered scenarios. Arbitrary definitions that inspect or
install budgets during their own body are not claimed timing-identical.

`scripts.port_play_budget_fixtures` records 24 actual Python sequences with
144 attempts, varying initial budgets, reapplication including zero, and two
seeds. Tests compare legal copies, count/presence, resources, piles, completed
plays, RNG and exact previews. Native tests cover Third Eye plus two replacement
Weaves at allowances 1/2/3, zero persistence/removal/expiry, owner/group scope,
Shiv spending exemption, queued bodies across depletion, strict zero-state
exchange and typed budget metadata and independently configurable spending/exemptions.

The [registered Time Warp Power](catalog/time_warp_power.md) has separate
entity evidence. Actual
virtual Shivs have [separate lifecycle evidence](shivs.md). Copied/replayed cards
and arbitrary mid-body allowance changes still need their own evidence. These execution checks are not learning
evidence or completion of the full port.
