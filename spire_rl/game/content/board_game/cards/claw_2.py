"""Claw 2 and upgrade; source: cards/BGBlue/BGClaw2.java and actions/BGClawAction.java."""

from ....definitions import (CardDefinition, CardKind, CardTag, Effect,
                             EffectType, Target)


def _effects(damage: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY),
        Effect(EffectType.GAIN_CARD_DAMAGE_BONUS, 1, Target.SELF,
               required_card_tag=CardTag.CLAW_2),
    )


UPGRADED = CardDefinition("BGClaw2+", 0, _effects(2),
                          card_kind=CardKind.ATTACK, tags=(CardTag.CLAW_2,))
CARD = CardDefinition("BGClaw2", 0, _effects(1),
                      card_kind=CardKind.ATTACK, tags=(CardTag.CLAW_2,),
                      upgrade=UPGRADED)
