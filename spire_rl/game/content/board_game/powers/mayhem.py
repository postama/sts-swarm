"""Mayhem's clickable autoplay; source: powers/BGMayhemPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target


POWER = PowerDefinition(
    "BGMayhemPower", (),
    active_effects=(Effect(EffectType.DRAW_AND_QUEUE_PLAY, 1, Target.SELF,
                           sequential_queued_play=True),),
    active_uses_per_turn=1,
    auto_activate_at_end_turn=True,
    active_scales_with_stacks=True,
)
