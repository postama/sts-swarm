"""Spent merchant event marker; source: relics/BGDiscardedMerchantEvent.java.

The source grants it after the first Exordium merchant event is skipped. It
cannot spawn as a relic or be used as event payment.
"""

from ....definitions import RelicDefinition


RELIC = RelicDefinition("BGDiscardedMerchantEvent", (), usable_as_payment=False)
