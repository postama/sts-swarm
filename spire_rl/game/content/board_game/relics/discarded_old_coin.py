"""Source UI marker; source: relics/BGDiscardedOldCoin.java.

The mod grants this marker after a Merchant or Courier redraw. The printed
board-game rule simply discards Old Coin, so playable flows do not grant it.
"""

from ....definitions import RelicDefinition


RELIC = RelicDefinition("BGDiscardedOld Coin", (), usable_as_payment=False)
