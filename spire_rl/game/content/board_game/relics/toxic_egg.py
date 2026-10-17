"""Toxic Egg; source: relics/BGToxicEgg2.java.

As with Molten Egg, uses are spent when an unupgraded matching card actually
receives an upgrade, then the relic is discarded. The mod can also decrement
on an already upgraded card and marks the spent relic used up in place.
"""

from ....definitions import CardKind, RelicDefinition


RELIC = RelicDefinition("BGToxic Egg 2", (), initial_charges=3,
                        upgrade_obtained_kinds=(CardKind.SKILL,),
                        free_upgrade_in_late_elite=True,
                        usable_as_payment=True, payment_requires_charge=True,
                        consumed_when_charges_deplete=True, price=8)
