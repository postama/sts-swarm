"""Fire Breathing; source: cards/BGRed/BGFireBreathing.java.

The mod applies the video game's FireBreathingPower. Status or Curse draws
queue row damage; the source has no separate mod power class.
"""

from ....definitions import (CardDefinition, CardKind, CardTag, DamageKind, Effect,
                             EffectType, PowerDefinition, Target, Trigger,
                             TriggeredEffect)


POWER = PowerDefinition("Fire Breathing", (), (
    TriggeredEffect(Trigger.CARD_DRAW, 1.0,
                    (Effect(EffectType.DEAL_DAMAGE, 1, Target.CHOSEN_ENEMY_ROW,
                            damage_kind=DamageKind.THORNS),),
                    scale_with_power_stacks=True,
                    requires_living_enemy=True,
                    drawn_card_kinds=(CardKind.CURSE,),
                    drawn_card_tags=(CardTag.BOARD_GAME_STATUS,)),
))


def _effects(damage: int) -> tuple[Effect, ...]:
    return (Effect(EffectType.APPLY_POWER, damage, Target.SELF, power=POWER),)


UPGRADED = CardDefinition("BGFire Breathing+", 1, _effects(3),
                          power=True, card_kind=CardKind.POWER)
CARD = CardDefinition("BGFire Breathing", 1, _effects(2),
                      power=True, card_kind=CardKind.POWER, upgrade=UPGRADED)
