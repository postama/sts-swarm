from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, Resource, Target, UseRelic,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.relics import CENTENNIAL_PUZZLE, RELICS
from spire_rl.game.engine import _resolve


def test_centennial_puzzle_draws_three_once_after_hp_loss():
    assert RELICS[CENTENNIAL_PUZZLE.key] is CENTENNIAL_PUZZLE
    state = new_game(deck=(), cards=CARDS, relics=(CENTENNIAL_PUZZLE,),
                     enemy_attack=0)
    state.draw_pile = ["BGStrike_R", "BGDefend_R", "BGStrike_B"]
    assert UseRelic(0) not in legal_actions(state)
    _resolve(state, Effect(EffectType.LOSE_HP, 1, Target.SELF))
    assert UseRelic(0) in legal_actions(state)
    used = step(state, UseRelic(0))
    assert used.hand == ["BGStrike_B", "BGDefend_R", "BGStrike_R"]
    assert used.draw_pile == []
    assert used.relic_uses == [1]
    assert UseRelic(0) not in legal_actions(used)


def test_centennial_puzzle_encoder_keeps_condition_and_draw_amount():
    tokens = mechanic_tokens(CENTENNIAL_PUZZLE)
    assert any(token.kind == 58 and token.resource == Resource.PLAYER_HP
               for token in tokens)
    assert any(token.effect_type == EffectType.DRAW_CARDS for token in tokens)
    assert CENTENNIAL_PUZZLE.active_effects[0].amount == 3
