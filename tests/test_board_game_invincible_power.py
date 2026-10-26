from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           PlayCard, PotionDefinition, Resource, Target,
                           UsePotion, new_game, step)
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
    assert any(t.kind == 303 and t.resource == Resource.PLAYER_HP_LOST_THIS_TURN
               for t in tokens)


def test_invincible_power_cannot_restore_spent_hp_allowance_by_stacking():
    potion = PotionDefinition("apply-invincible", (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=INVINCIBLE_PLAYER),
    ))
    loss = CardDefinition("lose-hp", 0, (
        Effect(EffectType.LOSE_HP, 2, Target.SELF),))
    state = new_game(deck=(), cards={loss.key: loss},
                     potions=(potion, potion), enemy_attack=0)
    state.hand = [loss.key]
    state.player_hp = 10

    protected = step(state, UsePotion(0))
    damaged = step(protected, PlayCard(0))
    assert damaged.player_hp == 9
    assert damaged.player_hp_loss_cap_remaining == 0
    repeated = step(damaged, UsePotion(0))
    assert repeated.player_hp_loss_cap_remaining == 0
    assert repeated.power_stacks[INVINCIBLE_PLAYER.key] == 1
