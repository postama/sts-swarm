"""Omniscience and upgrade; source: cards/BGPurple/BGOmniscience.java.

Choice and two queued plays: actions/BGOmniscienceAction.java.
"""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


EFFECTS = (
    Effect(EffectType.SEARCH_DRAW_TO_PLAY_TWICE, 1, Target.SELF),
    Effect(EffectType.SHUFFLE_DRAW_PILE, 0, Target.SELF),
)

UPGRADED = CardDefinition("BGOmniscience+", 2, EFFECTS,
                          exhaust=True, card_kind=CardKind.SKILL)
CARD = CardDefinition("BGOmniscience", 3, EFFECTS,
                      exhaust=True, card_kind=CardKind.SKILL, upgrade=UPGRADED)
