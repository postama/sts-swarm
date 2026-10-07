"""Pain curse; source: cards/BGCurse/BGPain.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


CARD = CardDefinition("BGPain", 0, (), playable=False, end_turn_effects=(
    Effect(EffectType.LOSE_HP, 1, Target.SELF, max_hand_size=2),
))
