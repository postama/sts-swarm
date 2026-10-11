"""Flying Sleeves and upgrade; source: cards/BGPurple/BGFlyingSleeves.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _hits(count: int) -> tuple[Effect, ...]:
    return (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),) * count


UPGRADED = CardDefinition("BGFlyingSleeves+", 1, _hits(3), retain=True)
CARD = CardDefinition("BGFlyingSleeves", 1, _hits(2), retain=True,
                      upgrade=UPGRADED)
