"""Centennial Puzzle; source: relics/BGCentennialPuzzle.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target


RELIC = RelicDefinition(
    "BGCentennialPuzzle", (),
    active_effects=(Effect(EffectType.DRAW_CARDS, 3, Target.SELF),),
    active_uses_per_combat=1,
    active_requires_player_hp_loss=True,
    usable_as_payment=True,
    price=8,
)
