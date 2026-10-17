"""Gremlin Horn; source: relics/BGGremlinHorn.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect
from ..cards.gremlin_horn_draw_a_card import CARD as DRAW_A_CARD
from ..cards.gremlin_horn_gain_energy import CARD as GAIN_ENERGY


RELIC = RelicDefinition("BGGremlin Horn", (
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF,
               min_enemy_roll=4, max_enemy_roll=4),
        Effect(EffectType.GAIN_ENERGY, 1, Target.SELF,
               min_enemy_roll=5, max_enemy_roll=5),
    )),
), die_ability_options=(
    DRAW_A_CARD.effects,
    GAIN_ENERGY.effects,
), usable_as_payment=True, price=8)
