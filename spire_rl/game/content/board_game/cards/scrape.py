"""Scrape and upgrade; source: cards/BGBlue/BGScrape.java and actions/BGScrapeAction.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(damage: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY),
        Effect(EffectType.MOVE_TOP_DISCARD_IF_COST_TO_HAND, 0, Target.SELF),
    )


UPGRADED = CardDefinition("BGScrape+", 1, _effects(3))
CARD = CardDefinition("BGScrape", 1, _effects(2), upgrade=UPGRADED)
