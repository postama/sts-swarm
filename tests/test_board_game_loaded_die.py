from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CopyDieAbility, DeclineDieCopy, EffectType,
                           Trigger, legal_actions, new_game, step)
from spire_rl.game.content.board_game.powers import (INVINCIBLE_PLAYER,
                                                     TRIGGER_ANY_DIE_ABILITY)
from spire_rl.game.content.board_game.relics import (INCENSE_BURNER,
                                                     LOADED_DIE, RELICS)


def test_loaded_die_blocks_on_four_and_five_and_grants_wildcard_on_six():
    for seed, roll in ((1, 4), (6, 5)):
        state = new_game(seed=seed, deck=(), relics=(LOADED_DIE,), enemy_attack=0)
        assert (state.enemy_roll, state.block) == (roll, 1)
        assert state.die_copy_any == 0
    six = new_game(seed=0, deck=(), relics=(LOADED_DIE,), enemy_attack=0)
    assert six.enemy_roll == 6
    assert six.block == 0
    assert six.power_stacks[TRIGGER_ANY_DIE_ABILITY.key] == 1
    assert legal_actions(six) == (CopyDieAbility(0), DeclineDieCopy())
    assert step(six, CopyDieAbility(0)).block == 1
    assert step(six, DeclineDieCopy()).block == 1


def test_loaded_die_encoder_preserves_rolls_and_copyable_ability():
    assert RELICS[LOADED_DIE.key] is LOADED_DIE
    tokens = mechanic_tokens(LOADED_DIE)
    assert sum(t.trigger == Trigger.DIE_LOCK for t in tokens) == 2
    assert any(t.trigger == Trigger.DIE_ABILITY for t in tokens)
    assert any(t.effect_type == EffectType.GAIN_BLOCK for t in tokens)
    assert any(t.effect_type == EffectType.APPLY_POWER for t in tokens)
    assert any(t.effect_type == EffectType.GRANT_DIE_COPY_ANY for t in tokens)


def test_loaded_die_copy_does_not_stack_incense_burner_on_six():
    state = new_game(seed=0, deck=(), relics=(LOADED_DIE, INCENSE_BURNER),
                     enemy_attack=0)
    assert state.enemy_roll == 6
    assert state.power_stacks[INVINCIBLE_PLAYER.key] == 1
    assert state.player_hp_loss_cap_remaining == 1

    copied = step(state, CopyDieAbility(1))

    assert copied.power_stacks[INVINCIBLE_PLAYER.key] == 1
    assert copied.player_hp_loss_cap_remaining == 1
    assert copied.die_copy_any == 0
