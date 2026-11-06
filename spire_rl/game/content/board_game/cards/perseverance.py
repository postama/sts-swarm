"""Perseverance and upgrade; source: cards/BGPurple/BGPerseverance.java.

The source flags Play Twice timing as unresolved. The printed retained-last-turn
condition is evaluated for each play of the physical card, including its replay.
"""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


def _effects(base_block: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.GAIN_BLOCK, base_block, Target.SELF),
        Effect(EffectType.GAIN_BLOCK, 2, Target.SELF,
               requires_retained_last_turn=True),
    )


UPGRADED = CardDefinition("BGPerseverance+", 1, _effects(2),
                          retain=True, card_kind=CardKind.SKILL)
CARD = CardDefinition("BGPerseverance", 1, _effects(1),
                      retain=True, upgrade=UPGRADED, card_kind=CardKind.SKILL)
