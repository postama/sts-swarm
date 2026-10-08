"""Second Wind and upgrade; source: cards/BGRed/BGSecondWind.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(block_per_card: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.EXHAUST_NON_ATTACK_HAND, 0, Target.SELF),
        Effect(EffectType.GAIN_BLOCK_PER_HAND_EXHAUSTED, block_per_card,
               Target.SELF, snapshot_before_effects=True),
    )


UPGRADED = CardDefinition("BGSecond Wind+", 1, _effects(2))
CARD = CardDefinition("BGSecond Wind", 1, _effects(1), upgrade=UPGRADED)
