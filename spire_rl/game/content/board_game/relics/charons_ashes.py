"""Charon's Ashes; source: relics/BGCharonsAshes.java."""

from ....definitions import (DamageKind, Effect, EffectType, RelicDefinition,
                             Target, Trigger, TriggeredEffect)
from ..powers.trigger_charons_ashes import POWER as WINDOW


EFFECTS = (
    Effect(EffectType.EXHAUST_CHOSEN_CARDS, 1, Target.SELF,
           min_chosen_cards=1),
    Effect(EffectType.DEAL_DAMAGE, 2, Target.CHOSEN_ENEMY,
           damage_kind=DamageKind.THORNS),
)


RELIC = RelicDefinition(
    "BGCharonsAshes", (
        TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
            Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=WINDOW),
        ), requires_die_rolls=(1, 2)),
    ),
    active_effects=EFFECTS,
    active_uses_per_turn=1,
    active_die_rolls=(1, 2),
    die_ability_effects=EFFECTS,
    die_two_ability_effects=EFFECTS,
    die_two_compatible=True,
    active_window_power=WINDOW,
    usable_as_payment=True,
    price=7,
)
