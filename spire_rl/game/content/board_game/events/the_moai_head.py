"""The Moai Head; source: events/BGTheMoaiHead.java.

Sacrifice one eligible relic for its actual getPrice() Gold value, or heal to
maximum HP before taking two normal damage. The source's 333 is used only for
the trade animation and metric; it does not determine the Gold gained.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGTheMoaiHead", (
    EventOptionDefinition("offer_relic", (
        Effect(EffectType.EXCHANGE_RELIC_FOR_GOLD, 1, Target.SELF),
    ), min_payable_relics=1),
    EventOptionDefinition("heal", (
        Effect(EffectType.HEAL_TO_MAX_HP, 0, Target.SELF),
        Effect(EffectType.TAKE_NORMAL_DAMAGE, 2, Target.SELF),
    )),
), locks_relic_activation=True)
