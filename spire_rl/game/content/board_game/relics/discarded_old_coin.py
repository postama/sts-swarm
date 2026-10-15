"""Spent Old Coin marker; source: relics/BGDiscardedOldCoin.java.

The Courier grants this marker when it draws Old Coin, then offers a second
relic. The marker has no trigger, cannot spawn in the reward deck, and cannot
be paid to an event.
"""

from ....definitions import RelicDefinition


RELIC = RelicDefinition("BGDiscardedOld Coin", (), usable_as_payment=False)
