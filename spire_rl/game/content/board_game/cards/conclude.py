"""Conclude and upgrade; source: cards/BGPurple/BGConclude.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers.conclusion import POWER as CONCLUSION


def _effects(hits: int) -> tuple[Effect, ...]:
    return (
        *(Effect(EffectType.DEAL_DAMAGE, 1, Target.ALL_ENEMIES)
          for _ in range(hits)),
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=CONCLUSION),
    )


UPGRADED = CardDefinition("BGConclude+", 1, _effects(3))
CARD = CardDefinition("BGConclude", 1, _effects(2), upgrade=UPGRADED)
