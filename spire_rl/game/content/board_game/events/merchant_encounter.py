"""Merchant Encounter; source: events/BGMerchantEncounter.java.

Outside the first Exordium event, the source constructs the shared Merchant
inside an EventRoom. On floor two it refunds Ssserpent Head and grants the
spent-event marker instead. The source's Old Coin redraw check only recognizes
ShopRoom. Its printed board-game rule also applies at this Merchant event, so
the shared shop setup discards and redraws it here.
"""

from ....definitions import EventDefinition, EventOptionDefinition
from ..relics import DISCARDED_MERCHANT_EVENT, SSSERPENT_HEAD


EVENT = EventDefinition("BGMerchantEncounter", (
    EventOptionDefinition("browse", opens_shop=True),
), first_exordium_floor_skip=True,
    first_exordium_skip_marker=DISCARDED_MERCHANT_EVENT,
    first_exordium_skip_refund_relic=SSSERPENT_HEAD,
    first_exordium_skip_refund_gold=2)
