"""Trip and upgrade; source: cards/BGColorless/BGTrip.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGTrip+", 2, (Effect(EffectType.APPLY_VULNERABLE, 3, Target.ENEMY),),
    exhaust=True,
)
CARD = CardDefinition(
    "BGTrip", 2, (Effect(EffectType.APPLY_VULNERABLE, 2, Target.ENEMY),),
    exhaust=True, upgrade=UPGRADED,
)
