"""Empty Fist and upgrade; source: cards/BGPurple/BGEmptyFist.java."""

from ....definitions import CardDefinition, Effect, EffectType, Stance, Target


def _effects(damage: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY),
        Effect(EffectType.CHANGE_STANCE, 0, Target.SELF, stance=Stance.NEUTRAL),
    )


UPGRADED = CardDefinition("BGEmptyFist+", 1, _effects(3))
CARD = CardDefinition("BGEmptyFist", 1, _effects(2), upgrade=UPGRADED)
