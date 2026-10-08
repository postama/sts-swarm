from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, UsePotion, legal_actions, new_game, step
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
