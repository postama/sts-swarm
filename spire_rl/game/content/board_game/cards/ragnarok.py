"""Ragnarok and upgrade. Source: cards/BGPurple/BGRagnarok.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _hits(count: int) -> tuple[Effect, ...]:
    first = Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY)
    followup = Effect(EffectType.DEAL_DAMAGE, 1, Target.CHOSEN_ENEMY)
    return (first,) + (followup,) * (count - 1)


UPGRADED = CardDefinition("BGRagnarok+", 3, _hits(6))
CARD = CardDefinition("BGRagnarok", 3, _hits(5), upgrade=UPGRADED)
