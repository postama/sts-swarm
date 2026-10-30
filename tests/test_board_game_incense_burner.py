from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CopyDieAbility, Effect, EffectType, EndTurn,
                           PotionDefinition, Target, Trigger, UsePotion,
                           new_game, step)
from spire_rl.game.content.board_game.powers import (INVINCIBLE_PLAYER,
                                                      TRIGGER_ANY_DIE_ABILITY)
from spire_rl.game.content.board_game.relics import INCENSE_BURNER, RELICS


def test_incense_burner_caps_hp_loss_only_on_die_six():
    on_six = new_game(seed=0, deck=(), relics=(INCENSE_BURNER,),
                      player_hp=10, enemy_attack=4)
    off_six = new_game(seed=4, deck=(), relics=(INCENSE_BURNER,),
                       player_hp=10, enemy_attack=4)
    assert on_six.enemy_roll == 6
    assert on_six.power_stacks[INVINCIBLE_PLAYER.key] == 1
    assert on_six.player_hp_loss_cap_remaining == 1
    assert off_six.enemy_roll == 3
    assert off_six.player_hp_loss_cap_remaining is None
    protected = step(on_six, EndTurn())
    exposed = step(off_six, EndTurn())
    assert protected.player_hp == 9
    assert exposed.player_hp == 6


def test_incense_burner_encoder_links_die_six_to_invincible():
    assert RELICS[INCENSE_BURNER.key] is INCENSE_BURNER
    tokens = mechanic_tokens(INCENSE_BURNER)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    apply = next(t for t in tokens if t.effect_type == EffectType.APPLY_POWER)
    assert apply.enemy_roll_condition == 1
    assert any(t.effect_type == EffectType.SET_HP_LOSS_CAP for t in tokens)
    assert any(t.effect_type == EffectType.CLEAR_HP_LOSS_CAP for t in tokens)


def test_incense_burner_ability_can_be_copied_on_another_roll():
    wildcard = PotionDefinition("test-wildcard", (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF,
               power=TRIGGER_ANY_DIE_ABILITY),
    ))
    state = new_game(seed=4, deck=(), relics=(INCENSE_BURNER,),
                     potions=(wildcard,), enemy_attack=0)
    assert state.enemy_roll == 3
    assert state.player_hp_loss_cap_remaining is None
    pending = step(state, UsePotion(0))
    copied = step(pending, CopyDieAbility(0))
    assert copied.player_hp_loss_cap_remaining == 1
    assert copied.power_stacks[INVINCIBLE_PLAYER.key] == 1


def test_incense_burner_invincible_expires_before_next_turn_damage():
    state = new_game(seed=0, deck=(), relics=(INCENSE_BURNER,),
                     player_hp=10, enemy_attack=4)
    protected = step(state, EndTurn())
    assert (protected.turn, protected.player_hp_loss_cap_remaining) == (2, None)

    next_turn = step(protected, EndTurn())
    assert next_turn.player_hp == 5
