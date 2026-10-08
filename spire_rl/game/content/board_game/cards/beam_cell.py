"""Beam Cell and upgrade; source: cards/BGBlue/BGBeamCell.java and actions/BGBeamCellConditionalVulnAction.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(*, unconditional: bool) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
        Effect(EffectType.APPLY_VULNERABLE, 1, Target.ENEMY,
               max_enemy_roll=None if unconditional else 3),
    )


UPGRADED = CardDefinition("BGBeamCell+", 1, _effects(unconditional=True))
CARD = CardDefinition("BGBeamCell", 1, _effects(unconditional=False), upgrade=UPGRADED)
