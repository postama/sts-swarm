"""Bullet Time and upgrade; source: cards/BGGreen/BGBulletTime.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


_EFFECTS = (
    Effect(EffectType.PREVENT_DRAW, 0, Target.SELF),
    Effect(EffectType.MAKE_CURRENT_HAND_FREE, 0, Target.SELF),
)


UPGRADED = CardDefinition("BGBulletTime+", 2, _EFFECTS)
CARD = CardDefinition("BGBulletTime", 3, _EFFECTS, upgrade=UPGRADED)
