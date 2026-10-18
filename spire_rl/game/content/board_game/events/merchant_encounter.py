"""Merchant Encounter; source: events/BGMerchantEncounter.java.

Outside the first Exordium event, the source constructs the shared Merchant
inside an EventRoom. On floor two it refunds Ssserpent Head and grants the
spent-event marker instead. The event-room Old Coin shop price is unresolved:
the mod's Old Coin redraw branch checks for ShopRoom, which this is not.
"""

from ....definitions import EventDefinition, EventOptionDefinition
from ..relics import DISCARDED_MERCHANT_EVENT, SSSERPENT_HEAD


EVENT = EventDefinition("BGMerchantEncounter", (
    EventOptionDefinition("browse", opens_shop=True),
), first_exordium_floor_skip=True,
    first_exordium_skip_marker=DISCARDED_MERCHANT_EVENT,
    first_exordium_skip_refund_relic=SSSERPENT_HEAD,
    first_exordium_skip_refund_gold=2)
