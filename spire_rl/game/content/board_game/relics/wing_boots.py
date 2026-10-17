"""Wing Boots; source: relics/BGWingBoots.java.

The source calls its relic BGWingedGreaves and permits three next-row map moves
that ignore the drawn paths. The localization directs discarding it afterward.
"""

from ....definitions import Effect, EffectType, RelicDefinition, Target


RELIC = RelicDefinition(
    "BGWingedGreaves", (),
    passive_effects=(Effect(EffectType.IGNORE_MAP_PATHS, 1, Target.SELF),),
    initial_charges=3,
    usable_as_payment=True,
    payment_requires_charge=True,
    consumed_when_charges_deplete=True,
    price=7,
)
