from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, Resource, Target,
                           Trigger, new_game, step)
from spire_rl.game.content.board_game.powers import INFINITE_BLADES, POWERS
from spire_rl.game.content.board_game.relics import SHIVS
from spire_rl.game.engine import _resolve


def test_infinite_blades_stacks_and_gains_shivs_each_turn():
    state = new_game(deck=(), enemy_attack=0)
    _resolve(state, Effect(EffectType.APPLY_POWER, 2, Target.SELF,
                           power=INFINITE_BLADES))
    assert (state.power_stacks[INFINITE_BLADES.key], state.shivs) == (2, 0)
    next_turn = step(state, EndTurn())
    assert (next_turn.turn, next_turn.shivs, next_turn.relics) == (2, 2, (SHIVS,))
    later = step(next_turn, EndTurn())
    assert (later.turn, later.shivs, later.relics) == (3, 4, (SHIVS,))


def test_infinite_blades_registered_and_encodes_turn_trigger_resource():
    assert POWERS[INFINITE_BLADES.key] is INFINITE_BLADES
    tokens = mechanic_tokens(INFINITE_BLADES)
    assert any(token.trigger == Trigger.TURN_START for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_SHIV and
               token.resource == Resource.SHIVS for token in tokens)
