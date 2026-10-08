"""Barrage and upgrade; source: cards/BGBlue/BGBarrage.java and actions/BGBarrageAction.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition("BGBarrage+", 1, (
    Effect(EffectType.DEAL_DAMAGE_PER_ORB, 1, Target.ENEMY,
           extra_orb_hits=1, snapshot_before_effects=True),
))
CARD = CardDefinition("BGBarrage", 1, (
    Effect(EffectType.DEAL_DAMAGE_PER_ORB, 1, Target.ENEMY,
           snapshot_before_effects=True),
), upgrade=UPGRADED)
