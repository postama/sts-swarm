from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, PotionDefinition,
                           Resource, Target, UsePotion, new_game, step)
from spire_rl.game.content.board_game.powers import INVINCIBLE_PLAYER, POWERS


def test_invincible_power_caps_one_total_hp_loss_and_expires():
    potion = PotionDefinition("apply-invincible", (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=INVINCIBLE_PLAYER),
    ))
    state = new_game(deck=(), potions=(potion,), enemy_attack=3)
    state.player_hp = 10
    protected = step(state, UsePotion(0))
    assert protected.player_hp_loss_cap_remaining == 1
    result = step(protected, EndTurn())
    assert result.player_hp == 9
    assert result.player_hp_loss_cap_remaining is None
    assert INVINCIBLE_PLAYER.key not in result.power_stacks


def test_invincible_power_registry_and_encoder_preserve_nonstacking_expiry():
    assert POWERS["BGIntangible"] is INVINCIBLE_PLAYER
    tokens = mechanic_tokens(INVINCIBLE_PLAYER)
    assert any(t.kind == 29 for t in tokens)
    assert any(t.effect_type == EffectType.SET_HP_LOSS_CAP
               and t.resource == Resource.PLAYER_HP for t in tokens)
    assert any(t.effect_type == EffectType.CLEAR_HP_LOSS_CAP
               and t.resource == Resource.PLAYER_HP for t in tokens)
