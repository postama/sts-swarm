"""True Grit and upgrade; source: cards/BGRed/BGTrueGrit.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(block: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.GAIN_BLOCK, block, Target.SELF),
        Effect(EffectType.EXHAUST_CHOSEN_CARDS, 1, Target.SELF,
               min_chosen_cards=1),
    )


UPGRADED = CardDefinition("BGTrue Grit+", 1, _effects(2))
CARD = CardDefinition("BGTrue Grit", 1, _effects(1), upgrade=UPGRADED)
