# Resource-scaled combat cards

Choke, Reach Heaven, Talk to the Hand, Dramatic Entrance and Wreath of Flame
compose existing typed quantities, hit groups, conditions, repetition and
one-shot end-turn abilities. They are maintained as individual definitions
and grouped as a five-card catalog commit. No entity-specific engine dispatch
or schema version changes are introduced.

Choke adds the target's current Weak and Poison before ordinary hit modifiers;
those tokens are not spent by the bonus. Talk to the Hand makes a separate
printed Block grant for each Miracle remaining when the Block text resolves.
Dexterity applies to each grant, the cap limits actual gains, and abilities
triggered by those gains wait until the card finishes. Immediate victory from
its initial hit skips the Block text. Dramatic Entrance uses the public combat
round count and the existing chosen-row/Boss selection.

## Pay before resolving held-token scaling

Official [rulebook v2.30](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf)
p.12 orders payment before resolving printed effects. Reach Heaven's imported
text scales with Miracles the player has. It therefore reads the tokens left
after direct payment. Python snapshots `current_play_miracles` before payment
for this damage expression, unlike its repeated Block expression. For example,
with zero Energy and two Miracles, paying for base Reach Heaven leaves one
token and deals three base damage; Python's automatic payment path deals four.

The shared resource-Attack generator preserves the raw automatic-payment HP
result and also runs an actual equivalent source action path: explicitly use
exactly the Miracle shortfall, then play the card. This exposes the post-payment
token count without replacing the engine's damage arithmetic. Card plays with
sufficient Energy remain ordinary parity. Imported card numerical values still
await fresh printed verification.

## Wreath of Flame at the Strength cap

The imported text says to gain X Strength and lose X at end of turn. Rulebook
p.24 limits Strength to eight. The port schedules loss of the declared X,
even if the cap prevented some of that gain. At seven Strength with X=3, gain
is capped at one and end-turn loss is three, leaving five. Python instead stores
only the actual gain as `temporary_strength` and returns to seven. This is a
documented text-based correction, not Python parity or fresh printed-card
verification. No specific official Wreath-of-Flame clarification was found in
the inspected rulebook or targeted source search. A later printed card/erratum
that changes this wording must be reconciled explicitly.

The expiry is a selectable end-turn ability under p.12. X=0 installs no expiry;
positive X still installs one when Strength starts at eight. Strength loss uses
the ordinary zero floor. The base physical card Exhausts and the upgrade
discards. Raw Python end-turn Strength is retained alongside the corrected
expectation in all fixtures, including later permanent gains.

## Verification

The shared generators are `resource_attack_fixtures` in
`scripts/port_basic_card_fixtures.py`, the parameterized row generator in
`scripts/port_conclude_fixtures.py`, and `chosen_x_temporary_fixtures` in
`scripts/port_flex_fixtures.py`. They exercise actual source plays and controlled
RNG. Native tests add full combat boundaries, separate Block facts, deferred
abilities, terminal interruption, preview and worker exchange. None of this
claims learned understanding or starts training.
