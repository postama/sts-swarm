from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.enemies import ENEMIES, RED_SLAVER


def test_red_slaver_die_faces_and_entangle_damage_through_block():
    assert ENEMIES[RED_SLAVER.key] is RED_SLAVER
    assert [move.rolls for move in RED_SLAVER.moves] == [(1, 2), (3, 4), (5, 6)]
    state = new_game(deck=("BGStrike_R",), cards=CARDS, enemy=RED_SLAVER)
    state.enemy_move_index = 0
    state.block = 1
    result = step(state, EndTurn())
    assert result.player_hp == state.player_hp - 1
    assert "BGDazed" in result.hand


def test_red_slaver_scrape_and_stab():
    state = new_game(deck=("BGStrike_R",), cards=CARDS, enemy=RED_SLAVER)
    state.enemy_move_index = 1
    scraped = step(state, EndTurn())
    assert scraped.player_hp == state.player_hp - 2
    assert scraped.player_vulnerable == 1
    state.enemy_move_index = 2
    stabbed = step(state, EndTurn())
    assert stabbed.player_hp == state.player_hp - 3
    assert stabbed.player_vulnerable == 0


def test_red_slaver_model_inputs_include_damage_vulnerable_and_dazed():
    tokens = mechanic_tokens(RED_SLAVER)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_VULNERABLE for token in tokens)
    assert any(token.effect_type == EffectType.ADD_TO_DRAW_TOP for token in tokens)
    assert [effect.type for effect in RED_SLAVER.moves[0].effects] == [
        EffectType.ADD_TO_DRAW_TOP, EffectType.DEAL_DAMAGE,
    ]
    assert [effect.type for effect in RED_SLAVER.moves[1].effects] == [
        EffectType.DEAL_DAMAGE, EffectType.APPLY_VULNERABLE,
    ]


def test_red_slaver_scrape_applies_vulnerable_after_blocked_hit():
    state = new_game(deck=(), enemy=RED_SLAVER, enemy_attack=0)
    state.enemy_move_index = 1
    state.block = 2
    scraped = step(state, EndTurn())
    assert scraped.player_hp == state.player_hp
    assert scraped.player_vulnerable == 1
