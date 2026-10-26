from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           EnemyDefinition, PlayCard, Target, Trigger,
                           UsePotion, legal_actions, new_game, step)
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
    assert any(token.trigger == Trigger.PLAYER_FATAL_HP_LOSS for token in tokens)
    assert any(token.effect_type == EffectType.HEAL_TO_HP and token.amount for token in tokens)


def test_fairy_potion_revives_after_lethal_direct_hp_loss():
    loss = CardDefinition("lethal-hp-cost", 0, (
        Effect(EffectType.LOSE_HP, 1, Target.SELF),))
    state = new_game(deck=(), cards={loss.key: loss},
                     potions=(FAIRY_POTION,), enemy_attack=0)
    state.hand = [loss.key]
    state.player_hp = 1

    revived = step(state, PlayCard(0))
    assert revived.player_hp == 2
    assert revived.potions == []
    assert revived.winner is None
    assert revived.player_hp_lost_this_turn == 1


def test_fairy_potion_waits_when_block_prevents_fatal_damage():
    state = new_game(deck=(), potions=(FAIRY_POTION,), enemy_attack=2)
    state.player_hp = 1
    state.block = 2
    after = step(state, EndTurn())
    assert after.player_hp == 1
    assert after.potions == [FAIRY_POTION]
