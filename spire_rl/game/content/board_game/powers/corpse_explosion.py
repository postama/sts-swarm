"""Corpse Explosion debuff; source: powers/BGCorpseExplosionPower.java.

The mod damages every enemy, while the card text specifies the marked enemy's
row. The playable rule uses the row printed on the card.
"""

from ....definitions import (DamageKind, Effect, EffectType, PowerDefinition,
                             Target, Trigger, TriggeredEffect)


POWER = PowerDefinition("BoardGame:BGCorpseExplosionPower", (), (
    TriggeredEffect(Trigger.ENEMY_DEFEATED, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY_ROW,
               damage_kind=DamageKind.THORNS),
    ), scale_with_power_stacks=True, requires_other_living_enemy=True),
))
