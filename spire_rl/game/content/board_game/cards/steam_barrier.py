"""Steam Barrier and upgrade; source: cards/BGBlue/BGSteamBarrier.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(block: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.GAIN_BLOCK, block, Target.SELF),
        Effect(EffectType.GAIN_BLOCK_IF_LAST_DISCARD_COST_ZERO, 1, Target.SELF),
    )


UPGRADED = CardDefinition("BGSteamBarrier+", 0, _effects(2))
CARD = CardDefinition("BGSteamBarrier", 0, _effects(1), upgrade=UPGRADED)
