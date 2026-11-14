"""Crippling Cloud and upgrade; source: cards/BGGreen/BGCripplingCloud.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(poison: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.APPLY_POISON, poison, Target.CHOSEN_ENEMY_ROW),
        Effect(EffectType.APPLY_WEAK, 1, Target.CHOSEN_ENEMY_ROW,
               reuse_previous_row_target=True),
    )


UPGRADED = CardDefinition("BGCripplingCloud+", 2, _effects(2), exhaust=True)
CARD = CardDefinition("BGCripplingCloud", 2, _effects(1), exhaust=True, upgrade=UPGRADED)
