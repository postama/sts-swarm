"""Corpse Explosion and upgrade; source: cards/BGGreen/BGCorpseExplosion.java.

The pinned mod allows one active Corpse Explosion debuff across the encounter.
Its damage action affects all enemies; the printed card specifies its row,
which is the rule used by the playable definition.
"""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers.corpse_explosion import POWER as CORPSE_EXPLOSION


def _effects(poison: int, explosion: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.APPLY_POISON, poison, Target.ENEMY),
        Effect(EffectType.ATTACH_CARD_TO_ENEMY, explosion, Target.ENEMY,
               power=CORPSE_EXPLOSION),
    )


UPGRADED = CardDefinition("BGCorpseExplosion+", 2, _effects(3, 10))
CARD = CardDefinition("BGCorpseExplosion", 2, _effects(2, 6), upgrade=UPGRADED)
