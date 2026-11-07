"""Dramatic Entrance and upgrade; source: cards/BGColorless/BGDramaticEntrance.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition("BGDramatic Entrance+", 0, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.CHOSEN_ENEMY_ROW, bonus_on_first_turn=3),
), exhaust=True)
CARD = CardDefinition("BGDramatic Entrance", 0, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.CHOSEN_ENEMY_ROW, bonus_on_first_turn=1),
), upgrade=UPGRADED, exhaust=True)
