"""Dark Shackles and upgrade; source: cards/BGColorless/BGDarkShackles.java and actions/BGDarkShacklesAction.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


UPGRADED = CardDefinition("BGDarkShackles+", 0, (
    Effect(EffectType.GAIN_BLOCK_PER_ATTACKING_ENEMY, 3, Target.SELF),
), card_kind=CardKind.SKILL, exhaust=True)
CARD = CardDefinition("BGDarkShackles", 0, (
    Effect(EffectType.GAIN_BLOCK_PER_ATTACKING_ENEMY, 2, Target.SELF),
), card_kind=CardKind.SKILL, exhaust=True, upgrade=UPGRADED)
