"""Feed and upgrade; source: cards/BGRed/BGFeed.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(strength: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),
        Effect(EffectType.GAIN_STRENGTH, strength, Target.SELF,
               requires_previous_damage_kill=True, excludes_minion=True),
    )


UPGRADED = CardDefinition("BGFeed+", 1, _effects(2), exhaust=True)
CARD = CardDefinition("BGFeed", 1, _effects(1),
                      exhaust=True, upgrade=UPGRADED)
