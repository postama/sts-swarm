"""Eruption and upgrade; source: cards/BGPurple/BGEruption.java."""

from ....definitions import CardDefinition, Effect, EffectType, Stance, Target


_EFFECTS = (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
    Effect(EffectType.CHANGE_STANCE, 0, Target.SELF, stance=Stance.WRATH),
)

UPGRADED = CardDefinition("BGEruption+", 1, _EFFECTS)
CARD = CardDefinition("BGEruption", 2, _EFFECTS, upgrade=UPGRADED)
