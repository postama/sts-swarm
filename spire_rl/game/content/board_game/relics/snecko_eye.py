"""Snecko Eye; source: relics/BGSneckoEye.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect
from ..cards.dazed import CARD as DAZED
from ..cards.gremlin_horn_gain_energy import CARD as GAIN_ENERGY
from ..cards.snecko_eye_draw_two_cards import CARD as DRAW_TWO_CARDS
from ..cards.snecko_eye_gain_dazed import CARD as GAIN_DAZED


_DRAW = DRAW_TWO_CARDS.effects
_ENERGY = GAIN_ENERGY.effects
_DAZED = GAIN_DAZED.effects

RELIC = RelicDefinition("BGSnecko Eye", (
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.DRAW_CARDS, 2, Target.SELF,
               min_enemy_roll=1, max_enemy_roll=2),
        Effect(EffectType.GAIN_ENERGY, 1, Target.SELF,
               min_enemy_roll=3, max_enemy_roll=4),
        Effect(EffectType.ADD_TO_DRAW_TOP, 1, Target.SELF, card=DAZED,
               min_enemy_roll=5, max_enemy_roll=6),
    )),
), die_ability_options=(_DRAW, _ENERGY, _DAZED),
    die_two_ability_effects=_DRAW, die_two_compatible=True, usable_as_payment=False, price=8)
