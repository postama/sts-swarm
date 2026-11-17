"""Shield's Block, attack, Strength, and facing penalties match the source."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseCardOption, Effect, EffectType,
                           EndTurn, PlayCard, Target, legal_actions, new_game, step)
from spire_rl.game.content.board_game.enemies import ENEMIES, SPIRE_SHIELD, SPIRE_SPEAR
from spire_rl.game.content.board_game.powers import DIFFERENT_ROWS, ZERO_DAMAGE
from spire_rl.game.engine import _resolve


ATTACK = CardDefinition("shield_test_attack", 0, (
    Effect(EffectType.DEAL_DAMAGE, 9, Target.ENEMY),))


def test_spire_shield_and_spear_cycle_with_shield_facing_penalties():
    state = new_game(deck=(), cards={ATTACK.key: ATTACK},
                     enemies=(SPIRE_SPEAR, SPIRE_SHIELD), enemy_rows=(1, 0),
                     player_hp=100)
    assert [member.row for member in state.enemy_members] == [1, 0]
    assert state.enemy_members[1].power_stacks[DIFFERENT_ROWS.key] == 1
    assert len(legal_actions(state)) == 2
    state = step(state, ChooseCardOption(0))
    assert state.energy == 2
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_members[1].block) == (96, 20)
    state = step(state, ChooseCardOption(0))
    assert state.no_draw
    state = step(state, EndTurn())
    assert state.player_hp == 88
    state = step(state, ChooseCardOption(0))
    assert state.power_stacks[ZERO_DAMAGE.key] == 1
    state.hand = [ATTACK.key]
    blocked = step(state, PlayCard(0, enemy_index=1))
    assert blocked.enemy_members[1].hp == 30
    state = step(blocked, EndTurn())
    assert (state.player_hp, state.enemy_members[0].strength,
            state.enemy_members[1].strength) == (79, 2, 2)
    assert ZERO_DAMAGE.key not in state.power_stacks


def test_spire_shield_registered_and_encodes_facing_effects():
    assert ENEMIES[SPIRE_SHIELD.key] is SPIRE_SHIELD
    assert SPIRE_SHIELD.scripted_moves[1].effects[0].target == Target.ALL_PLAYERS
    tokens = mechanic_tokens(SPIRE_SHIELD)
    assert sum(token.kind == 22 for token in tokens) == 3
    assert any(token.effect_type == EffectType.LOSE_ENERGY for token in tokens)
    assert any(token.effect_type == EffectType.PREVENT_DRAW for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_POWER
               for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_PLAYERS for token in tokens)
    assert all(effect.target == Target.SELF
               for effect in SPIRE_SHIELD.facing_effects_by_move[0])


def test_spire_shield_strengthens_only_living_enemies():
    state = new_game(deck=(), enemies=(SPIRE_SHIELD, SPIRE_SPEAR),
                     enemy_rows=(0, 1), player_hp=100)
    state.switch_enemy(1)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 100, Target.ENEMY))
    state.switch_enemy(0)
    for _ in range(3):
        state = step(state, ChooseCardOption(0))
        state = step(state, EndTurn())
    assert state.enemy_members[0].strength == 2
    assert state.enemy_members[1].strength == 0
