"""Strike Dummy; source: relics/BGStrikeDummy.java."""

from ....definitions import CardTag, Effect, EffectType, RelicDefinition, Target

RELIC = RelicDefinition(
    "BGStrikeDummy", (),
    (Effect(EffectType.GAIN_CARD_DAMAGE_BONUS, 1, Target.SELF,
            required_card_tag=CardTag.STARTER_STRIKE),),
    usable_as_payment=True, price=8,
)
