"""Spirit Shield and upgrade; source: cards/BGPurple/BGSpiritShield.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


_BLOCK = (Effect(EffectType.GAIN_BLOCK_PER_CARD_IN_HAND, 1, Target.SELF),)

UPGRADED = CardDefinition("BGSpiritShield+", 2, _BLOCK)
CARD = CardDefinition("BGSpiritShield", 2, _BLOCK, exhaust=True,
                      upgrade=UPGRADED)
