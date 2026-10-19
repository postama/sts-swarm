"""Run choices made at a campfire, including the board-game Ruby Key."""

from dataclasses import dataclass

from .definitions import ActKey, Effect, EffectType, Target


@dataclass(frozen=True, slots=True)
class CampfireRecall:
    """Spend the one campfire action to obtain the Ruby Key."""

    reward: Effect


CAMPFIRE_RECALL = CampfireRecall(Effect(
    EffectType.GAIN_ACT_KEY, 1, Target.SELF, act_key=ActKey.RUBY))
