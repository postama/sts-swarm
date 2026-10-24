"""Medium Spike Slime variants; source: monsters/bgexordium/BGSpikeSlime_M.java.

BGExordium.getSummonSpikeSlime supplies 2DV, V2D, DV2, or VD2.
The bestiary marks V as acting last.
"""

from ....definitions import Effect, EffectType, EnemyDefinition, EnemyMove, Target
from ..cards.dazed import CARD as DAZED


PATTERNS = ("2DV", "V2D", "DV2", "VD2")


def make_spike_slime_medium(pattern: str, *, hp: int = 5,
                            poison: int = 0) -> EnemyDefinition:
    if pattern not in PATTERNS or hp <= 0 or poison < 0:
        raise ValueError("invalid medium Spike Slime variant")
    choices = {
        "2": ("tackle_2", (Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),)),
        "D": ("spit_dazed", (
            Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
            Effect(EffectType.ADD_TO_DRAW_TOP, 1, Target.PLAYER, card=DAZED),
        )),
        "V": ("lick_vulnerable", (
            Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
            Effect(EffectType.APPLY_VULNERABLE, 1, Target.PLAYER),
        )),
    }
    moves = tuple(EnemyMove(choices[code][0], (2 * index + 1, 2 * index + 2),
                            choices[code][1], acts_last=(code == "V"))
                  for index, code in enumerate(pattern))
    prebattle = ((Effect(EffectType.APPLY_POISON, poison, Target.ENEMY),)
                 if poison else ())
    suffix = f"_hp{hp}_poison{poison}" if (hp, poison) != (5, 0) else ""
    return EnemyDefinition(f"BGSpikeSlime_M_{pattern}{suffix}", hp, 0,
                           moves=moves, prebattle_effects=prebattle)


VARIANTS = tuple(make_spike_slime_medium(pattern) for pattern in PATTERNS)
ENEMY = VARIANTS[0]
