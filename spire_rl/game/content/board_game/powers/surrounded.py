"""Shield and Spear facing choice; source: powers/BGSurroundedPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target, Trigger, TriggeredEffect
from ..cards.shield_spear_shield import CARD as SHIELD_OPTION
from ..cards.shield_spear_spear import CARD as SPEAR_OPTION


POWER = PowerDefinition("BGSurroundedPower", (), (
    TriggeredEffect(Trigger.TURN_START_AFTER_INTENT, 1.0, (
        Effect(EffectType.CHOOSE_CARD_OPTION, 0, Target.SELF,
               options=(SHIELD_OPTION, SPEAR_OPTION),
               required_living_enemy_index=0),
    )),
), max_stacks=1)
