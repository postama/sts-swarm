"""Iron Wave's Spear option. Source: cards/BGRed/BGIronWaveSpear.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


CARD = CardDefinition("BGIronWaveSpear", 0, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
), playable=False, card_kind=CardKind.STATUS,
    option_damage_uses_attack_modifiers=True)
