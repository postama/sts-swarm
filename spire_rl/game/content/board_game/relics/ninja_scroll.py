"""Ninja Scroll; source: relics/BGNinjaScroll.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target
from ..cards.shiv_surrogate import CARD as SHIV


RELIC = RelicDefinition("BGNinjaScroll", (), active_effects=(
    Effect(EffectType.PLAY_VIRTUAL_ATTACK, 2, Target.CHOSEN_ENEMY, card=SHIV),
), active_uses_per_combat=1, usable_as_payment=False, price=6)
