"""Claw and upgrade; source: cards/BGBlue/BGClaw.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(bonus: int) -> tuple[Effect, ...]:
    return (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY,
                   bonus_if_last_discard_cost_zero=bonus),)


UPGRADED = CardDefinition("BGClaw+", 0, _effects(2))
CARD = CardDefinition("BGClaw", 0, _effects(1), upgrade=UPGRADED)
