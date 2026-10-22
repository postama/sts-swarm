"""Battle Hymn's clickable damage; source: powers/BGBattleHymnPower.java."""

from ....definitions import (DamageKind, Effect, EffectType, PowerDefinition,
                             Stance, Target)


POWER = PowerDefinition(
    "BGBattleHymnPower", (),
    active_effects=(
        Effect(EffectType.DEAL_DAMAGE, 1, Target.CHOSEN_ENEMY,
               damage_kind=DamageKind.THORNS, excludes_stance=Stance.WRATH),
        Effect(EffectType.DEAL_DAMAGE, 2, Target.CHOSEN_ENEMY,
               damage_kind=DamageKind.THORNS, requires_stance=Stance.WRATH),
    ),
    active_uses_per_turn=1,
    auto_activate_at_end_turn=True,
    active_scales_with_stacks=True,
)
