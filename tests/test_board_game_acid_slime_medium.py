import math

from spire_rl.encoding import SemanticEntityEncoder
from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.enemies import ACID_SLIME_MEDIUM_VARIANTS, ENEMIES
from spire_rl.game.content.board_game.enemies.acid_slime_medium import make_acid_slime_medium
from spire_rl.game.definitions import EffectType, Target


def test_medium_acid_slime_variants_match_source_die_tables():
    assert [tuple(move.key for move in enemy.moves) for enemy in ACID_SLIME_MEDIUM_VARIANTS] == [
        ("corrosive_spit", "tackle", "lick_weak"),
        ("lick_weak", "corrosive_spit", "tackle"),
        ("tackle", "lick_weak", "corrosive_spit"),
        ("lick_weak", "tackle", "corrosive_spit"),
    ]
    for enemy in ACID_SLIME_MEDIUM_VARIANTS:
        assert ENEMIES[enemy.key] is enemy
        assert enemy.hp == 5
        assert [move.rolls for move in enemy.moves] == [(1, 2), (3, 4), (5, 6)]


def test_medium_acid_slime_spit_and_lick():
    state = new_game(enemy=ACID_SLIME_MEDIUM_VARIANTS[0])
    state.enemy_move_index = 0
    spat = step(state, EndTurn())
    assert spat.player_hp == 28
    assert "BGDazed" in spat.hand
    spat.enemy_move_index = 2
    licked = step(spat, EndTurn())
    assert (licked.player_hp, licked.player_weak) == (28, 1)


def test_medium_acid_slime_inherited_poison_and_encoder():
    poisoned = make_acid_slime_medium("CAL", poison=2)
    state = new_game(enemy=poisoned)
    assert (state.enemy_hp, state.enemy_poison) == (5, 2)
    tokens = mechanic_tokens(ACID_SLIME_MEDIUM_VARIANTS[0])
    assert any(token.effect_type == EffectType.ADD_TO_DRAW_TOP
               and token.target == Target.PLAYER
               and token.resource == Resource.DRAW_PILE_CARDS
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_WEAK
               and token.resource == Resource.PLAYER_WEAK
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.resource == Resource.PLAYER_HP
               and token.amount == math.log1p(2) for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(poisoned).shape == (16,)


def test_medium_acid_slime_spit_places_dazed_above_existing_draw_cards():
    state = new_game(deck=(), cards=CARDS, hand_size=1,
                     enemy=ACID_SLIME_MEDIUM_VARIANTS[0])
    state.draw_pile = ["BGDefend_R"]
    state.enemy_move_index = 0
    after = step(state, EndTurn())
    assert after.hand == ["BGDazed"]
    assert after.draw_pile == ["BGDefend_R"]


def test_medium_acid_slime_inherited_poison_keeps_board_game_tokens():
    state = new_game(deck=(), enemy=make_acid_slime_medium("CAL", poison=2))
    state.enemy_move_index = 2
    after = step(state, EndTurn())
    assert (after.enemy_hp, after.enemy_poison) == (3, 2)
