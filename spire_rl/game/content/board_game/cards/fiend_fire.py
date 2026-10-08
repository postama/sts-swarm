"""Fiend Fire and upgrade; source: cards/BGRed/BGFiendFire.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(damage_per_card: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.EXHAUST_HAND, 0, Target.SELF),
        Effect(EffectType.DEAL_DAMAGE_PER_HAND_EXHAUSTED,
               damage_per_card, Target.ENEMY, snapshot_before_effects=True),
    )


UPGRADED = CardDefinition("BGFiend Fire+", 2, _effects(2), exhaust=True)
CARD = CardDefinition("BGFiend Fire", 2, _effects(1),
                      exhaust=True, upgrade=UPGRADED)
