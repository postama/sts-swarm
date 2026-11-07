"""Hyperbeam and upgrade; source: cards/BGBlue/BGHyperbeam.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(damage: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, damage, Target.CHOSEN_ENEMY_ROW),
        Effect(EffectType.REMOVE_ALL_ORBS, 0, Target.SELF),
    )


UPGRADED = CardDefinition("BGHyperbeam+", 2, _effects(7))
CARD = CardDefinition("BGHyperbeam", 2, _effects(5), upgrade=UPGRADED)
