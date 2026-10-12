from spire_rl.game import Effect, EffectType, EndTurn, EnemyDefinition, Target, new_game, step
from spire_rl.game.definitions import ScriptedEnemyMove
from spire_rl.game.content.board_game.cards.burn import CARD as BURN


def test_enemy_can_add_status_to_player_discard_and_it_acts_after_draw():
    enemy = EnemyDefinition("burner", 10, 0, scripted_moves=(ScriptedEnemyMove(
        "burn", (Effect(EffectType.ADD_TO_DISCARD, 1, Target.PLAYER, card=BURN),)
    ),))
    state = new_game(deck=(), enemy=enemy, player_hp=10, hand_size=1)
    state = step(state, EndTurn())
    assert state.hand == [BURN.key]
    state = step(state, EndTurn())
    assert state.player_hp == 9
