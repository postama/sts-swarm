"""Hand of Greed and upgrade; source: cards/BGColorless/BGHandOfGreed.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(bonus: int) -> tuple[Effect, ...]:
    return (Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY,
                   min_player_gold=10, bonus_if_player_gold=bonus),)


UPGRADED = CardDefinition("BGHandOfGreed+", 2, _effects(5))
CARD = CardDefinition("BGHandOfGreed", 2, _effects(3), upgrade=UPGRADED)
