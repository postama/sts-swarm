"""Sash Whip; source: cards/BGPurple/BGSashWhip.java and actions/BGSashWhipAction.java."""

from ....definitions import CardDefinition, Effect, EffectType, Stance, Target


def _effects(weak: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
        Effect(EffectType.APPLY_WEAK, weak, Target.ENEMY,
               requires_stance=Stance.CALM),
    )


UPGRADED = CardDefinition("BGSashWhip+", 1, _effects(2))
CARD = CardDefinition("BGSashWhip", 1, _effects(1), upgrade=UPGRADED)
