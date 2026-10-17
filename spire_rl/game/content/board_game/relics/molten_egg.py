"""Molten Egg; source: relics/BGMoltenEgg2.java.

The source comment and board-game text spend a use only when an obtained Attack
is upgraded, then discard the relic after three uses. The mod also decrements
for an already upgraded Attack and marks the spent relic used up in place.
"""

from ....definitions import CardKind, RelicDefinition


RELIC = RelicDefinition("BGMolten Egg 2", (), initial_charges=3,
                        upgrade_obtained_kinds=(CardKind.ATTACK,),
                        free_upgrade_in_late_elite=True,
                        usable_as_payment=True, payment_requires_charge=True,
                        consumed_when_charges_deplete=True, price=8)
