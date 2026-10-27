from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (BuyPurchaseOffer, ChooseCourierDeck, Effect, EffectType,
                           EndTurn, EnemyDefinition, Resource, Target, UseRelic,
                           begin_combat, legal_actions, new_game, new_run, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.relics import (CENTENNIAL_PUZZLE, RELICS,
                                                      THE_COURIER)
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
    assert any(token.effect_type == EffectType.DRAW_CARDS
               and token.amount > 0 for token in tokens)
    assert CENTENNIAL_PUZZLE.active_effects[0].amount == 3


def test_centennial_puzzle_needs_actual_hp_loss_and_remains_ready_next_turn():
    state = new_game(deck=(), relics=(CENTENNIAL_PUZZLE,), enemy_attack=1)
    _resolve(state, Effect(EffectType.GAIN_BLOCK, 1, Target.SELF))
    blocked = step(state, EndTurn())
    assert blocked.player_hp == state.player_hp
    assert UseRelic(0) not in legal_actions(blocked)
    hurt = step(blocked, EndTurn())
    assert hurt.player_hp == state.player_hp - 1
    assert UseRelic(0) in legal_actions(hurt)


def test_centennial_puzzle_bought_after_hp_loss_is_immediately_usable():
    run = new_run((), {}, player_hp=10, gold=8, relics=(THE_COURIER,),
                  relic_deck=(CENTENNIAL_PUZZLE.key,))
    combat = begin_combat(run, EnemyDefinition("puzzle-dummy", 20, 1))
    hurt = step(combat, EndTurn())
    assert hurt.player_hp == combat.player_hp - 1
    offered = step(step(hurt, UseRelic(0)), ChooseCourierDeck("relic"))
    bought = step(offered, BuyPurchaseOffer())
    assert bought.relics == (THE_COURIER, CENTENNIAL_PUZZLE)
    assert UseRelic(1) in legal_actions(bought)
