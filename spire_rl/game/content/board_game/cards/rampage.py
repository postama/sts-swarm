"""Rampage and upgrade; source: cards/BGRed/BGRampage.java and actions/BGRampageAction.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


_DAMAGE = Effect(EffectType.DEAL_DAMAGE_EQUAL_EXHAUST_PILE, 0, Target.ENEMY)
UPGRADED = CardDefinition("BGRampage+", 1, (
    Effect(EffectType.EXHAUST_CHOSEN_CARDS, 1, Target.SELF, min_chosen_cards=1),
    _DAMAGE,
))
CARD = CardDefinition("BGRampage", 1, (_DAMAGE,), upgrade=UPGRADED)
