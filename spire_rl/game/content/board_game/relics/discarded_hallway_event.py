"""Spent hallway event marker; source: relics/BGDiscardedHallwayEvent.java.

The source grants it after the first Exordium hallway event is skipped. It
cannot spawn as a relic or be used as event payment.
"""

from ....definitions import RelicDefinition


RELIC = RelicDefinition("BGDiscardedHallwayEvent", (), usable_as_payment=False)
