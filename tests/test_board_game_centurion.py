"""Pinned sources: monsters/bgcity/BGCenturion.java and BoardGame.java."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.enemies import (CENTURION_VARIANTS,
                                                      ENEMIES, HEALER_VARIANTS)
from spire_rl.game.content.board_game.enemies.centurion import make_centurion
from spire_rl.game.engine import _set_enemy_move_for_roll


STRIKE = CardDefinition("centurion_test_strike", 1, (
    Effect(EffectType.DEAL_DAMAGE, 12, Target.ENEMY),
))


def test_centurion_patterns_and_fury_are_registered():
    assert {enemy.key for enemy in CENTURION_VARIANTS} <= ENEMIES.keys()
    assert [enemy.hp for enemy in CENTURION_VARIANTS] == [15, 15]
    assert [[move.key for move in enemy.moves] for enemy in CENTURION_VARIANTS] == [
        ["protect_healer", "slash"], ["slash", "protect_healer"],
    ]
    assert all(enemy.on_ally_defeat_keys == tuple(
        healer.key for healer in HEALER_VARIANTS) for enemy in CENTURION_VARIANTS)
    with pytest.raises(ValueError, match="unsupported"):
        make_centurion("BB")


def test_centurion_protects_healer_and_slashes_on_other_rolls():
    state = new_game(deck=(), enemies=(CENTURION_VARIANTS[0], HEALER_VARIANTS[0]),
                     player_hp=20)
    _set_enemy_move_for_roll(state, 1)
    state.switch_enemy(1)
    _set_enemy_move_for_roll(state, 1)
    state.switch_enemy(0)
    protected = step(state, EndTurn())
    assert protected.enemy_block == 0
    protected.switch_enemy(1)
    assert protected.enemy_block == 3
    protected.switch_enemy(0)
    _set_enemy_move_for_roll(protected, 4)
    protected.switch_enemy(1)
    _set_enemy_move_for_roll(protected, 1)
    protected.switch_enemy(0)
    slashed = step(protected, EndTurn())
    assert slashed.player_hp == 17


@pytest.mark.parametrize("centurion", CENTURION_VARIANTS)
def test_healer_death_turns_centurion_to_persistent_fury(centurion):
    state = new_game(deck=(), cards={STRIKE.key: STRIKE},
                     enemies=(centurion, HEALER_VARIANTS[0]),
                     player_hp=20)
    state.hand = [STRIKE.key]
    _set_enemy_move_for_roll(state, 1)
    enraged = step(state, PlayCard(0, enemy_index=1))
    assert (enraged.enemy_strength, enraged.enemy_attack,
            enraged.enemy_ally_defeat_move_active) == (1, 4, True)
    assert enraged.enemy_override_move.key == "fury"
    first = step(enraged, EndTurn())
    assert first.player_hp == 16
    assert first.enemy_attack == 4
    second = step(first, EndTurn())
    assert second.player_hp == 12


@pytest.mark.parametrize("centurion,protect_roll", (
    (CENTURION_VARIANTS[0], 1), (CENTURION_VARIANTS[1], 4),
))
def test_centurion_both_patterns_protect_healer_before_hp_loss(
        centurion, protect_roll):
    state = new_game(deck=(), cards={STRIKE.key: STRIKE},
                     enemies=(centurion, HEALER_VARIANTS[0]))
    _set_enemy_move_for_roll(state, protect_roll)
    state.switch_enemy(1)
    _set_enemy_move_for_roll(state, 1)
    state.switch_enemy(0)
    protected = step(state, EndTurn())
    assert protected.enemy_members[0].block == 0
    assert protected.enemy_members[1].block == 3
    protected.hand = [STRIKE.key]
    damaged = step(protected, PlayCard(0, enemy_index=1))
    assert damaged.enemy_members[1].block == 0
    assert damaged.enemy_members[1].hp == 3
    assert damaged.enemy_members[0].hp == 15


def test_centurion_model_input_has_partner_block_and_fury_reaction():
    tokens = mechanic_tokens(CENTURION_VARIANTS[0])
    assert any(token.effect_type == EffectType.GAIN_BLOCK
               and token.target == Target.OTHER_ENEMIES
               and token.amount == math.log1p(3) for token in tokens)
    assert any(token.kind == 165 and token.trigger == Trigger.ALLY_DEFEATED
               for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_STRENGTH
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.kind == 166 for token in tokens)
