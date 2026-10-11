"""Crush Joints and upgrade; source: cards/BGPurple/BGCrushJoints.java."""

from ....definitions import CardDefinition, Effect, EffectType, Stance, Target


def _effects(damage: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY),
        Effect(EffectType.APPLY_VULNERABLE, 1, Target.ENEMY,
               requires_stance=Stance.WRATH),
    )


UPGRADED = CardDefinition("BGCrushJoints+", 1, _effects(2))
CARD = CardDefinition("BGCrushJoints", 1, _effects(1), upgrade=UPGRADED)
