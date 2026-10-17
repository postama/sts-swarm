"""Omamori; source: relics/BGOmamori.java.

The source cancels acquisition of BG Curse cards. Its charge counter and
depletion logic are commented out, so prevention does not consume the relic.
"""

from ....definitions import CardKind, RelicDefinition


RELIC = RelicDefinition("BGOmamori", (), usable_as_payment=True,
                        prevent_card_obtain_kinds=(CardKind.CURSE,), price=5)
