from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, Trigger
from spire_rl.game.content.board_game.powers import ONE_TURN_RETAIN_CARDS, POWERS


def test_runic_pyramid_power_retains_any_number_once_then_expires():
    power = ONE_TURN_RETAIN_CARDS
    assert POWERS[power.key] is power
    assert power.key == "BGOneTurnRetain Cards"
    assert power.expires_after_end_turn
    assert len(power.triggered_effects) == 1
    triggered = power.triggered_effects[0]
    assert triggered.trigger == Trigger.END_TURN
    assert triggered.effects[0].type == EffectType.GAIN_TEMP_RETAIN_ALL
    assert any(token.effect_type == EffectType.GAIN_TEMP_RETAIN_ALL
               for token in mechanic_tokens(power))
