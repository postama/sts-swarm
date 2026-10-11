"""Talk to the Hand and upgrade; source: cards/BGPurple/BGTalkToTheHand.java."""

from ....definitions import CardDefinition, Effect, EffectType, Resource, Target


_BLOCK = Effect(EffectType.GAIN_BLOCK_PER_RESOURCE, 1, Target.SELF,
                repeat_resource=Resource.MIRACLES)

UPGRADED = CardDefinition("BGTalkToTheHand+", 1, (
    Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),
    _BLOCK,
))

CARD = CardDefinition("BGTalkToTheHand", 1, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
    _BLOCK,
), upgrade=UPGRADED)
