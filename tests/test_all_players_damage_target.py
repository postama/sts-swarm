"""Area player effects keep their target semantics in solo combat and model inputs."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, EndTurn,
                           EnemyDefinition, Target, new_game, step)
from spire_rl.game.definitions import EnemyMove


ENEMY = EnemyDefinition("area-player-attack", 5, 0, moves=(
    EnemyMove("area", (1, 2, 3, 4, 5, 6), (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ALL_PLAYERS),)),))


def test_all_players_damage_hits_the_solo_player_and_encodes_area_target():
    state = new_game(deck=(), enemy=ENEMY)
    state.block = 1
    after = step(state, EndTurn())
    assert after.player_hp == state.player_hp - 1
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_PLAYERS
               for token in mechanic_tokens(ENEMY))


def test_all_players_status_insertion_adds_one_card_to_solo_draw_pile():
    status = CardDefinition("area-status", 0, (), playable=False,
                            card_kind=CardKind.STATUS)
    enemy = EnemyDefinition("area-status-enemy", 5, 0, moves=(
        EnemyMove("daze", (1, 2, 3, 4, 5, 6), (
            Effect(EffectType.ADD_TO_DRAW_TOP, 1, Target.ALL_PLAYERS,
                   card=status),)),))
    state = new_game(deck=(), cards={status.key: status}, enemy=enemy,
                     hand_size=1)
    after = step(state, EndTurn())
    assert after.hand == [status.key]
    assert any(token.effect_type == EffectType.ADD_TO_DRAW_TOP
               and token.target == Target.ALL_PLAYERS
               for token in mechanic_tokens(enemy))
