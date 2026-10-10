from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, Trigger
from spire_rl.game.content.board_game.powers import POWERS, TEMPORARY_RETAIN_CARDS


def test_temporary_retain_power_matches_end_turn_source_behavior():
    power = TEMPORARY_RETAIN_CARDS
    assert POWERS[power.key] is power
    assert power.expires_after_end_turn
    assert len(power.triggered_effects) == 1
    triggered = power.triggered_effects[0]
    assert triggered.trigger == Trigger.END_TURN
    assert triggered.scale_with_power_stacks
    assert triggered.effects[0].type == EffectType.GAIN_TEMP_CHOSEN_RETAIN
    assert any(token.effect_type == EffectType.GAIN_TEMP_CHOSEN_RETAIN
               for token in mechanic_tokens(power))
