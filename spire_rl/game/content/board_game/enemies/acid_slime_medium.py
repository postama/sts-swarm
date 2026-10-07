"""Medium Acid Slime variants; source: monsters/bgexordium/BGAcidSlime_M.java.

BGExordium.getSummonAcidSlime supplies CAL, LCA, ALC, or LAC.
"""

from ....definitions import Effect, EffectType, EnemyDefinition, EnemyMove, Target
from ..cards.dazed import CARD as DAZED


PATTERNS = ("CAL", "LCA", "ALC", "LAC")


def make_acid_slime_medium(pattern: str, *, poison: int = 0) -> EnemyDefinition:
    if pattern not in PATTERNS or poison < 0:
        raise ValueError("invalid medium Acid Slime variant")
    choices = {
        "C": ("corrosive_spit", (
            Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
            Effect(EffectType.ADD_TO_DRAW_TOP, 1, Target.PLAYER, card=DAZED),
        )),
        "L": ("lick_weak", (Effect(EffectType.APPLY_WEAK, 1, Target.PLAYER),)),
        "A": ("tackle", (Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),)),
    }
    moves = tuple(EnemyMove(choices[code][0], (2 * index + 1, 2 * index + 2),
                            choices[code][1]) for index, code in enumerate(pattern))
    prebattle = ((Effect(EffectType.APPLY_POISON, poison, Target.ENEMY),)
                 if poison else ())
    suffix = f"_poison{poison}" if poison else ""
    return EnemyDefinition(f"BGAcidSlime_M_{pattern}{suffix}", hp=5, attack=0,
                           moves=moves, prebattle_effects=prebattle)


VARIANTS = tuple(make_acid_slime_medium(pattern) for pattern in PATTERNS)
ENEMY = VARIANTS[0]
