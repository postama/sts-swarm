"""Go for the Eyes and upgrade; source: cards/BGBlue/BGGoForTheEyes.java and actions/BGGoForTheEyesConditionalWeakAction.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(*, unconditional: bool) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
        Effect(EffectType.APPLY_WEAK, 1, Target.ENEMY,
               min_enemy_roll=None if unconditional else 4),
    )


UPGRADED = CardDefinition("BGGoForTheEyes+", 0, _effects(unconditional=True))
CARD = CardDefinition("BGGoForTheEyes", 0, _effects(unconditional=False),
                      upgrade=UPGRADED)
