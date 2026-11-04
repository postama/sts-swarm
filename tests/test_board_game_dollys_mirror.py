"""Dolly's Mirror grants a die-ability copy on roll one."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CopyDieAbility, DeclineDieCopy, EffectType, Trigger,
                           new_game, step)
from spire_rl.game.content.board_game.powers import TRIGGER_ANY_DIE_ABILITY
from spire_rl.game.content.board_game.relics import DOLLYS_MIRROR, HORN_CLEAT, RELICS


def test_dollys_mirror_grants_wildcard_and_copies_other_die_relic():
    state = new_game(seed=3, deck=(), relics=(DOLLYS_MIRROR, HORN_CLEAT),
                     enemy_attack=0)
    assert state.enemy_roll == 1
    assert state.die_copy_any == 1
    assert state.power_stacks[TRIGGER_ANY_DIE_ABILITY.key] == 1
    copied = step(state, CopyDieAbility(1))
    assert copied.block == state.block + 1
    assert copied.die_copy_any == 0
    assert TRIGGER_ANY_DIE_ABILITY.key not in copied.power_stacks
    off_roll = new_game(seed=4, deck=(), relics=(DOLLYS_MIRROR,),
                        enemy_attack=0)
    assert off_roll.enemy_roll == 3
    assert off_roll.die_copy_any == 0


def test_dollys_mirror_encodes_die_trigger_and_copy_power():
    assert RELICS[DOLLYS_MIRROR.key] is DOLLYS_MIRROR
    tokens = mechanic_tokens(DOLLYS_MIRROR)
    assert any(token.trigger == Trigger.DIE_LOCK for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_POWER
               and token.enemy_roll_condition
               and token.min_enemy_roll > 0 for token in tokens)
    assert any(token.trigger == Trigger.DIE_ABILITY for token in tokens)


def test_dollys_mirror_declined_copy_falls_back_to_one_block():
    state = new_game(seed=3, deck=(), relics=(DOLLYS_MIRROR,),
                     enemy_attack=0)
    assert state.enemy_roll == 1
    assert state.die_copy_any == 1
    declined = step(state, DeclineDieCopy())
    assert declined.block == state.block + 1
    assert declined.die_copy_any == 0
    assert TRIGGER_ANY_DIE_ABILITY.key not in declined.power_stacks
