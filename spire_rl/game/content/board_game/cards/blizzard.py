"""Blizzard and upgrade; source: cards/BGBlue/BGBlizzard.java and actions/BGBlizzardAction.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..orbs import FROST


def _effects(damage: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE_PER_ORB, damage, Target.CHOSEN_ENEMY_ROW,
               orb=FROST, snapshot_before_effects=True,
               zero_hit_attack_status=True),
    )


UPGRADED = CardDefinition("BGBlizzard+", 1, _effects(3))
CARD = CardDefinition("BGBlizzard", 1, _effects(2), upgrade=UPGRADED)
