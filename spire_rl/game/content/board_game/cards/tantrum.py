"""Tantrum and upgrade; source: cards/BGPurple/BGTantrum.java."""

from ....definitions import CardDefinition, Effect, EffectType, Stance, Target


_ENTER_WRATH = Effect(EffectType.CHANGE_STANCE, 0, Target.SELF,
                      stance=Stance.WRATH)

UPGRADED = CardDefinition("BGTantrum+", 1, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
    _ENTER_WRATH,
), rebound=True)

CARD = CardDefinition("BGTantrum", 1, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
    _ENTER_WRATH,
), rebound=True, upgrade=UPGRADED)
