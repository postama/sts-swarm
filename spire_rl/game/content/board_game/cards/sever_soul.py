"""Sever Soul and upgrade; source: cards/BGRed/BGSeverSoul.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(damage: int, maximum_exhaust: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY),
        Effect(EffectType.EXHAUST_CHOSEN_CARDS, maximum_exhaust, Target.SELF,
               min_chosen_cards=1),
    )


UPGRADED = CardDefinition("BGSever Soul+", 2, _effects(4, 2))
CARD = CardDefinition("BGSever Soul", 2, _effects(3, 1), upgrade=UPGRADED)
