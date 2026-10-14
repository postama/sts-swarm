"""Molten Egg; source: relics/BGMoltenEgg2.java.

The source comment and board-game text spend a use only when an obtained Attack
is upgraded. The mod's onObtainCard method also decrements for an already
upgraded Attack; this definition follows the stated rule.
"""

from ....definitions import CardKind, RelicDefinition


RELIC = RelicDefinition("BGMolten Egg 2", (), initial_charges=3,
                        upgrade_obtained_kinds=(CardKind.ATTACK,),
                        free_upgrade_in_late_elite=True,
                        usable_as_payment=True, payment_requires_charge=True)
