"""Dark; source: orbs/BGDark.java, actions/BGChannelAction.java."""

from ....definitions import Effect, EffectType, OrbDefinition, Target

ORB = OrbDefinition(
    "BGDark",
    passive_effects=(),
    evoke_effects=(Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY,
                          bonus_per_power_played=1),),
    max_count_with_empty_slots=3,
    loop_eligible=False,
)
