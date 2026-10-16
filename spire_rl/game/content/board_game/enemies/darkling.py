"""Darkling patterns; source: monsters/bgbeyond/BGDarkling.java.

BoardGame.java uses 2S3, 32S, and S32 in the encounter. The source also
defines an alternating ---- pattern, though its encounter line is commented.
"""

from ....definitions import Effect, EffectType, EnemyDefinition, EnemyMove, ScriptedEnemyMove, Target
from ..powers.regrow import POWER as REGROW


PATTERNS = ("2S3", "32S", "S32", "----")


def make_darkling(pattern: str) -> EnemyDefinition:
    if pattern not in PATTERNS:
        raise ValueError("unsupported Darkling move pattern")
    harden = (
        Effect(EffectType.GAIN_BLOCK, 3, Target.ENEMY),
        Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
    )
    chomp = (Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),) * 2
    nip = (
        Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),
        Effect(EffectType.HEAL, 2, Target.ENEMY),
    )
    choices = {"S": ("harden", harden), "2": ("chomp", chomp),
               "3": ("nip", nip)}
    moves = (tuple(EnemyMove(choices[code][0], (index * 2 + 1,
                                                index * 2 + 2), choices[code][1])
                   for index, code in enumerate(pattern)) if pattern != "----" else ())
    scripted = ((ScriptedEnemyMove("harden", harden),
                 ScriptedEnemyMove("chomp", chomp)) if pattern == "----" else ())
    return EnemyDefinition(f"BGDarkling_{pattern}", hp=8, attack=0,
                           moves=moves, scripted_moves=scripted,
                           scripted_loop_start=0 if scripted else None,
                           prebattle_effects=(Effect(EffectType.APPLY_POWER, 1,
                                                     Target.ENEMY, power=REGROW),),
                           revival_group="BGDarkling")


VARIANTS = tuple(make_darkling(pattern) for pattern in PATTERNS)
ENEMY = VARIANTS[0]
