"""Dagger Spray and upgrade; source: cards/BGGreen/BGDaggerSpray.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _hits(count: int) -> tuple[Effect, ...]:
    return (Effect(EffectType.DEAL_DAMAGE, 1, Target.ALL_ENEMIES),) * count


UPGRADED = CardDefinition("BGDaggerSpray+", 1, _hits(3))
CARD = CardDefinition("BGDaggerSpray", 1, _hits(2), upgrade=UPGRADED)
