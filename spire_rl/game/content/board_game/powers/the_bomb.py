"""The Bomb countdown. Source: powers/BGTheBombPower.java."""

from ....definitions import (DamageKind, Effect, EffectType, PowerDefinition,
                             Target, Trigger, TriggeredEffect)


def _bomb_power(damage: int) -> PowerDefinition:
    return PowerDefinition(
        f"BGTheBomb:{damage}", (), (
            TriggeredEffect(Trigger.END_TURN_BEFORE_CARDS, 1.0, (
                Effect(EffectType.DEAL_DAMAGE, damage, Target.ALL_ENEMIES,
                       damage_kind=DamageKind.THORNS),
            )),
        ), exhaust_source_on_expiry=True,
        remove_power_play_count_on_expiry=True,
        timed_trigger_on_expiry_only=True,
    )


POWER = _bomb_power(10)
UPGRADED_POWER = _bomb_power(12)
