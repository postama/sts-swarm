from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game.content.board_game.powers import CURL_UP, POWERS
from spire_rl.game.definitions import EffectType, Target, Trigger


def test_curl_up_source_power_is_registered_and_encodes_its_reaction():
    assert POWERS[CURL_UP.key] is CURL_UP
    effect, = CURL_UP.stack_effects
    assert (effect.type, effect.amount, effect.target) == (EffectType.GAIN_CURL_UP, 2, Target.ENEMY)
    assert any(token.effect_type == EffectType.GAIN_CURL_UP
               and token.trigger == Trigger.ENEMY_HIT_SURVIVE
               for token in mechanic_tokens(CURL_UP))
