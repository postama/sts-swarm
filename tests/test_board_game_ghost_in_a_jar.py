from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Resource, Target, UsePotion, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.potions import GHOST_IN_A_JAR, POTIONS
from spire_rl.game.content.board_game.powers import INVINCIBLE_PLAYER


def test_ghost_in_a_jar_caps_hp_loss_and_is_consumed():
    state = new_game(deck=(), potions=(GHOST_IN_A_JAR,), enemy_attack=4)
    state.player_hp = 10
    state.block = 1
    assert UsePotion(0) in legal_actions(state)
    protected = step(state, UsePotion(0))
    assert protected.potions == []
    assert protected.power_stacks[INVINCIBLE_PLAYER.key] == 1
    result = step(protected, EndTurn())
    assert result.player_hp == 9
    assert result.player_hp_loss_cap_remaining is None


def test_ghost_in_a_jar_encoder_links_potion_to_power():
    assert POTIONS["BGGhostInAJar"] is GHOST_IN_A_JAR
    tokens = mechanic_tokens(GHOST_IN_A_JAR)
    assert any(t.effect_type == EffectType.APPLY_POWER for t in tokens)
    assert any(t.effect_type == EffectType.SET_HP_LOSS_CAP for t in tokens)
    assert any(t.effect_type == EffectType.CLEAR_HP_LOSS_CAP for t in tokens)
    assert any(t.kind == 303 and t.resource == Resource.PLAYER_HP_LOST_THIS_TURN
               for t in tokens)


def test_ghost_in_a_jar_counts_hp_lost_before_drinking_it():
    loss = CardDefinition("early-loss", 0, (
        Effect(EffectType.LOSE_HP, 1, Target.SELF),))
    state = new_game(deck=(), cards={loss.key: loss},
                     potions=(GHOST_IN_A_JAR,), enemy_attack=3)
    state.hand = [loss.key]
    state.player_hp = 10

    damaged = step(state, PlayCard(0))
    assert damaged.player_hp == 9
    protected = step(damaged, UsePotion(0))
    assert protected.player_hp_loss_cap_remaining == 0
    assert protected.potions == []
    after = step(protected, EndTurn())
    assert after.player_hp == 9
