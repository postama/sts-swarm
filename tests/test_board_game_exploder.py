from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Resource, Target, Trigger, new_game, step
from spire_rl.game.content.board_game.enemies import ENEMIES, EXPLODER
from spire_rl.game.content.board_game.powers import EXPLOSIVE


def test_exploder_attacks_pauses_then_explodes_and_dies():
    state = new_game(deck=(), enemy=EXPLODER)
    assert (state.enemy_hp, state.enemy_attack) == (8, 3)
    assert state.enemy_power_stacks[EXPLOSIVE.key] == 3
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_hp, state.enemy_attack) == (27, 8, 0)
    assert state.enemy_power_stacks[EXPLOSIVE.key] == 2
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_hp, state.enemy_attack) == (27, 8, 10)
    assert state.enemy_power_stacks[EXPLOSIVE.key] == 1
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_hp, state.winner) == (17, 0, "player")


def test_exploder_blast_respects_block_and_lethal_blast_loses():
    state = new_game(deck=(), player_hp=10, enemy=EXPLODER)
    state.block = 3
    state = step(state, EndTurn())
    assert state.player_hp == 10
    state = step(state, EndTurn())
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_hp, state.winner) == (0, 0, "enemy")


def test_exploder_self_destructs_when_blast_is_fully_blocked():
    state = new_game(deck=(), enemy=EXPLODER)
    state = step(step(state, EndTurn()), EndTurn())
    state.block = 10
    finished = step(state, EndTurn())
    assert (finished.player_hp, finished.enemy_hp, finished.winner) == (
        27, 0, "player")


def test_exploder_encodes_full_sequence_and_self_defeat():
    assert ENEMIES[EXPLODER.key] is EXPLODER
    tokens = mechanic_tokens(EXPLODER)
    assert sum(token.kind == 22 for token in tokens) == 3
    assert any(token.kind == 23 for token in tokens)
    assert sum(token.effect_type == EffectType.DEAL_DAMAGE for token in tokens) == 2
    assert any(token.effect_type == EffectType.DEFEAT_SELF for token in tokens)
    assert any(token.kind == 144 for token in tokens)
    assert EXPLODER.scripted_moves[0].effects[0].target == Target.PLAYER
    assert EXPLODER.scripted_moves[2].effects[0].target == Target.ALL_PLAYERS
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_PLAYERS for token in tokens)


def test_explosive_power_counts_down_without_own_blast_effect():
    assert EXPLOSIVE.max_stacks == 3
    assert EXPLOSIVE.decrement_stacks_on_enemy_turn_end
    assert not EXPLOSIVE.stack_effects
    assert not EXPLOSIVE.triggered_effects
    assert not EXPLOSIVE.active_effects
    tokens = mechanic_tokens(EXPLOSIVE)
    assert any(token.kind == 144
               and token.trigger == Trigger.ENEMY_TURN_END
               and token.resource == Resource.TURN_NUMBER
               for token in tokens)
