"""Thunder Strike and upgrade; source: cards/BGBlue/BGThunderStrike.java and actions/BGThunderStrikeAction.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..orbs import LIGHTNING


def _effects(damage: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE_PER_ORB, damage, Target.CHOSEN_ENEMY_ROW,
               orb=LIGHTNING, snapshot_before_effects=True,
               zero_hit_attack_status=True),
    )


UPGRADED = CardDefinition("BGThunderStrike+", 3, _effects(6), strike=True)
CARD = CardDefinition("BGThunderStrike", 3, _effects(4),
                      upgrade=UPGRADED, strike=True)
