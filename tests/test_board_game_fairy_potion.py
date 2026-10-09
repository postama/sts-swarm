from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, EnemyDefinition,
                           Target, Trigger, UsePotion, legal_actions, new_game, step)
from spire_rl.game.content.board_game.potions import FAIRY_POTION, POTIONS
from spire_rl.game.definitions import ScriptedEnemyMove


def test_fairy_potion_automatically_revives_after_lethal_damage():
    state = new_game(deck=(), potions=(FAIRY_POTION,), enemy_attack=2)
    state.player_hp = 1
    assert not any(isinstance(action, UsePotion) for action in legal_actions(state))
    result = step(state, EndTurn())
    assert (result.player_hp, result.potions) == (2, [])
    assert state.potions == [FAIRY_POTION]


def test_fairy_potion_does_not_protect_remaining_hits():
    enemy = EnemyDefinition("three_hits", 10, 0, scripted_moves=(
        ScriptedEnemyMove("triple", (
            Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
            Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
            Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
        )),
    ), scripted_loop_start=0)
    state = new_game(deck=(), potions=(FAIRY_POTION,), enemy=enemy)
    state.player_hp = 1
    result = step(state, EndTurn())
    assert (result.player_hp, result.potions, result.winner) == (0, [], "enemy")


def test_fairy_potion_registered_and_encodes_fatal_damage_heal():
    assert POTIONS[FAIRY_POTION.key] is FAIRY_POTION
    tokens = mechanic_tokens(FAIRY_POTION)
    assert any(token.trigger == Trigger.PLAYER_FATAL_DAMAGE for token in tokens)
    assert any(token.effect_type == EffectType.HEAL and token.amount for token in tokens)
