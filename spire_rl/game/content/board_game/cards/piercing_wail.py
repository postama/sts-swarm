"""Piercing Wail and upgrade; source: cards/BGGreen/BGPiercingWail.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(block: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.GAIN_BLOCK, block, Target.SELF),
        Effect(EffectType.APPLY_WEAK, 1, Target.CHOSEN_ENEMY_ROW),
    )


UPGRADED = CardDefinition("BGPiercingWail+", 1, _effects(3), exhaust=True)
CARD = CardDefinition("BGPiercingWail", 1, _effects(1),
                      exhaust=True, upgrade=UPGRADED)
