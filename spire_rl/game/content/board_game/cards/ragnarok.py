"""Ragnarok and upgrade. Source: cards/BGPurple/BGRagnarok.java.

The source chooses a target for every follow-up hit. Combat currently has one
enemy, so each hit resolves against that enemy.
"""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _hits(count: int) -> tuple[Effect, ...]:
    hit = Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY)
    return (hit,) * count


UPGRADED = CardDefinition("BGRagnarok+", 3, _hits(6))
CARD = CardDefinition("BGRagnarok", 3, _hits(5), upgrade=UPGRADED)
