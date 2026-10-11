"""Flurry of Blows and upgrade; source: cards/BGPurple/BGFlurryOfBlows.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


_HIT = Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY)
_BONUS_HIT = Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY,
                    requires_stance_changed_this_turn=True)

UPGRADED = CardDefinition("BGFlurryOfBlows+", 0,
                          (_HIT, _BONUS_HIT, _BONUS_HIT))
CARD = CardDefinition("BGFlurryOfBlows", 0, (_HIT, _BONUS_HIT),
                      upgrade=UPGRADED)
