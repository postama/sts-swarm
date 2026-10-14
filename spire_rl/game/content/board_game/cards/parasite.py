"""Parasite curse; source: cards/BGCurse/BGParasite.java.

Its source batches removal events before applying two HP loss per removed copy.
The run transition resolves the same total when each copy is removed.
"""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


CARD = CardDefinition("BGParasite", -1, (), playable=False,
                      card_kind=CardKind.CURSE,
                      on_master_deck_remove_effects=(
                          Effect(EffectType.LOSE_HP, 2, Target.SELF),))
