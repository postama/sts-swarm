"""Coffee Dripper; source: relics/BGCoffeeDripper.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target


RELIC = RelicDefinition("BGCoffee Dripper", (), passive_effects=(
    Effect(EffectType.GAIN_ENERGY_PER_TURN, 1, Target.SELF),
), prevents_campfire_rest=True, usable_as_payment=False)
