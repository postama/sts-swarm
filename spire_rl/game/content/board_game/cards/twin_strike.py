"""Twin Strike and upgrade; source: cards/BGRed/BGTwinStrike.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _hits(damage: int) -> tuple[Effect, ...]:
    hit = Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY)
    return (hit, hit)


UPGRADED = CardDefinition("BGTwin Strike+", 1, _hits(2), strike=True)
CARD = CardDefinition("BGTwin Strike", 1, _hits(1), upgrade=UPGRADED, strike=True)
