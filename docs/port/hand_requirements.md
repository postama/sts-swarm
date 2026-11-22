# Other-hand play requirements

`Card.play_condition` is a typed `Condition` over the current pre-play state,
replacing `other_hand_filter`. The default is an empty conjunction. Clash checks
that the hand contains no non-Attacks. Signature Move compares its Attack count
to a conditional count of its source in hand, so automatic plays from other zones
also reject any other Attack. Source exclusion is explicit in these expressions.

Where required, the predicate explicitly discounts the source copy; another copy with the same
definition remains subject to the predicate. An otherwise empty hand satisfies
the requirement. The static `playable` flag still applies, as do affordability,
targeting, phase and pending-decision rules. Effects cannot use their eventual
reward to bypass these checks. The requirement is recomputed from the visible
hand whenever legal actions are requested; card play and previews reject actions
outside that same mask before payment.

The shared catalog supplies immutable traits. Names, hidden draw identities and
RNG are not consulted. The model-facing card mechanics and strict card/catalog
exchange include the condition, including upgrades and frozen pending-card
completion definitions. Its presence is required rather than silently defaulted
by an older decoder.

Behavior tests cover all five card kinds, misleading names, another physical
copy of the same definition, changes after public movement, an empty other-hand,
static unplayability, exact execution/previews, name invariance and required
serialization fields. Catalog-specific authority and additional requirements
belong with each card. This is a shared structured condition, not an
arbitrary-code play predicate or evidence of learned understanding.
