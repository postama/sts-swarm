"""Bronze Orb patterns; source: monsters/bgcity/BGBronzeOrb.java.

BGTheCity.java supplies 3DB, 3BD, DB3, and B3D. The Block move targets
the Bronze Automaton that summoned this orb.
"""

from ....definitions import Effect, EffectType, EnemyDefinition, EnemyMove, Target
from ..cards.dazed import CARD as DAZED


PATTERNS = ("3DB", "3BD", "DB3", "B3D")


def make_bronze_orb(pattern: str) -> EnemyDefinition:
    if pattern not in PATTERNS:
        raise ValueError("unsupported Bronze Orb pattern")
    choices = {
        "3": ("beam_3", (Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),)),
        "D": ("beam_dazed", (
            Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
            Effect(EffectType.ADD_TO_DRAW_TOP, 1, Target.PLAYER, card=DAZED),
        )),
        "B": ("protect_automaton", (
            Effect(EffectType.GAIN_BLOCK, 3, Target.SUMMONER),
        )),
    }
    moves = tuple(EnemyMove(choices[code][0], (index * 2 + 1,
                                                index * 2 + 2), choices[code][1])
                  for index, code in enumerate(pattern))
    return EnemyDefinition(f"BGBronzeOrb_{pattern}", hp=19, attack=0,
                           moves=moves)


VARIANTS = tuple(make_bronze_orb(pattern) for pattern in PATTERNS)
ENEMY = VARIANTS[0]
