"""Toxic Egg; source: relics/BGToxicEgg2.java.

As with Molten Egg, uses are spent when an unupgraded matching card actually
receives an upgrade. The mod's implementation can also decrement on an already
upgraded card; the board-game description says the relic upgrades the card.
"""

from ....definitions import CardKind, RelicDefinition


RELIC = RelicDefinition("BGToxic Egg 2", (), initial_charges=3,
                        upgrade_obtained_kinds=(CardKind.SKILL,),
                        free_upgrade_in_late_elite=True,
                        usable_as_payment=True, payment_requires_charge=True)
