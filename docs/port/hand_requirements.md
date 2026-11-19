# Other-hand play requirements

`Card.other_hand_filter` requires every other physical card in the owner's hand
to match a typed `CardFilter`. The default matches all cards. This supports
all-other-cards-are-Attacks and no-other-Attacks requirements by composing the
existing kind predicate and negation, without entity-name dispatch.

The physical copy being played is excluded; another copy with the same
definition remains subject to the predicate. An otherwise empty hand satisfies
the requirement. The static `playable` flag still applies, as do affordability,
targeting, phase and pending-decision rules. Effects cannot use their eventual
reward to bypass these checks. The requirement is recomputed from the visible
hand whenever legal actions are requested; card play and previews reject actions
outside that same mask before payment.

The shared catalog supplies immutable traits. Names, hidden draw identities and
RNG are not consulted. The model-facing card mechanics and strict card/catalog
exchange include the filter, including upgrades and frozen pending-card
completion definitions. Its presence is required rather than silently defaulted
by an older decoder.

Behavior tests cover all five card kinds, misleading names, another physical
copy of the same definition, changes after public movement, an empty other-hand,
static unplayability, exact execution/previews, name invariance and required
serialization fields. Catalog-specific authority and additional requirements
belong with each card. This is a bounded trait condition, not a general
arbitrary-code play predicate or evidence of learned understanding.
