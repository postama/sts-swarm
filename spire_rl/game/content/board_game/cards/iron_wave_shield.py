"""Iron Wave's Shield option. Source: cards/BGRed/BGIronWaveShield.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


CARD = CardDefinition("BGIronWaveShield", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
), playable=False, card_kind=CardKind.STATUS,
    option_damage_uses_attack_modifiers=True)
