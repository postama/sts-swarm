from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Effect, EffectType, Resource, Target, new_game
from spire_rl.game.content.board_game.powers import BUFFER, POWERS
from spire_rl.game.engine import _resolve


def test_buffer_power_prevents_one_hp_loss_without_a_source_card():
    state = new_game(deck=(), enemy_attack=0)
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=BUFFER))
    _resolve(state, Effect(EffectType.LOSE_HP, 2, Target.SELF))
    assert state.player_hp == 30
    assert BUFFER.key not in state.power_stacks
    _resolve(state, Effect(EffectType.LOSE_HP, 2, Target.SELF))
    assert state.player_hp == 28


def test_buffer_power_registered_and_encodes_hp_prevention_and_source_exhaust():
    assert POWERS[BUFFER.key] is BUFFER
    tokens = mechanic_tokens(BUFFER)
    assert any(token.kind == 43 and token.resource == Resource.PLAYER_HP
               for token in tokens)
    assert any(token.kind == 44 and token.resource == Resource.EXHAUST_PILE_CARDS
               for token in tokens)
