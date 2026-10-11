"""Fear No Evil; source: cards/BGPurple/BGFearNoEvil.java and actions/BGFearNoEvilAction.java."""

from ....definitions import CardDefinition, Effect, EffectType, Stance, Target


def _effects(damage: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY),
        Effect(EffectType.CHANGE_STANCE, 0, Target.SELF, stance=Stance.CALM,
               requires_stance=Stance.WRATH),
    )


UPGRADED = CardDefinition("BGFearNoEvil+", 1, _effects(3))
CARD = CardDefinition("BGFearNoEvil", 1, _effects(2), upgrade=UPGRADED)
