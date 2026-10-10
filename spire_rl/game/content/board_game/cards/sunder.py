"""Sunder and upgrade; source: cards/BGBlue/BGSunder.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(damage: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY),
        Effect(EffectType.GAIN_ENERGY, 3, Target.SELF,
               requires_previous_damage_kill=True),
    )


UPGRADED = CardDefinition("BGSunder+", 3, _effects(7))
CARD = CardDefinition("BGSunder", 3, _effects(5), upgrade=UPGRADED)
