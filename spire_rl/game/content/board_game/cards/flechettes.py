"""Flechettes; source: cards/BGGreen/BGFlechettes.java, actions/BGFlechetteAction.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


UPGRADED = CardDefinition("BGFlechettes+", 1, (
    Effect(EffectType.DEAL_DAMAGE_PER_SKILL_IN_HAND, 1, Target.ENEMY,
           extra_skill_hits=1, snapshot_before_effects=True),
), card_kind=CardKind.ATTACK)

CARD = CardDefinition("BGFlechettes", 1, (
    Effect(EffectType.DEAL_DAMAGE_PER_SKILL_IN_HAND, 1, Target.ENEMY,
           snapshot_before_effects=True),
), upgrade=UPGRADED, card_kind=CardKind.ATTACK)
