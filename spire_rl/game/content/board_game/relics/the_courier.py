"""The Courier; source: relics/BGTheCourier.java.

Once per combat, choose the relic or potion deck, then buy or discard its top
item. The shared purchase transition handles source prices and Old Coin redraw.
"""

from ....definitions import Effect, EffectType, RelicDefinition, Target


RELIC = RelicDefinition(
    "BGTheCourier", (),
    active_effects=(Effect(EffectType.OFFER_COURIER_PURCHASE, 1, Target.SELF),),
    active_uses_per_combat=1,
    usable_as_payment=True,
    price=6,
)
