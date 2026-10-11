"""Charon's Ashes; source: relics/BGCharonsAshes.java."""

from ....definitions import DamageKind, Effect, EffectType, RelicDefinition, Target


EFFECTS = (
    Effect(EffectType.EXHAUST_CHOSEN_CARDS, 1, Target.SELF,
           min_chosen_cards=1),
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY,
           damage_kind=DamageKind.THORNS),
)


RELIC = RelicDefinition(
    "BGCharonsAshes", (),
    active_effects=EFFECTS,
    active_uses_per_turn=1,
    active_die_rolls=(1, 2),
    die_ability_effects=EFFECTS,
    die_two_ability_effects=EFFECTS,
    die_two_compatible=True,
)
