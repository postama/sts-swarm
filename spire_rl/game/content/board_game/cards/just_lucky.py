"""Just Lucky and upgrade; source: cards/BGPurple/BGJustLucky.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(damage: int, scry: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY),
        Effect(EffectType.SCRY, scry, Target.SELF, max_enemy_roll=3),
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF, min_enemy_roll=4),
    )


UPGRADED = CardDefinition("BGJustLucky+", 0, _effects(2, 2))
CARD = CardDefinition("BGJustLucky", 0, _effects(1, 1), upgrade=UPGRADED)
