import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, Resource, Target, new_game,
                           step)
from spire_rl.game.content.board_game.enemies import ENEMIES, GREMLIN_WIZARD


def test_gremlin_wizard_charges_then_attacks_each_turn():
    state = new_game(deck=(), enemy=GREMLIN_WIZARD)
    assert (state.enemy_hp, state.enemy_attack) == (4, 0)
    charged = step(state, EndTurn())
    assert (charged.player_hp, charged.enemy_attack) == (30, 3)
    first_blast = step(charged, EndTurn())
    second_blast = step(first_blast, EndTurn())
    assert (first_blast.player_hp, first_blast.enemy_attack) == (27, 3)
    assert (second_blast.player_hp, second_blast.enemy_attack) == (24, 3)


def test_gremlin_wizard_encoder_preserves_charge_and_attack_sequence():
    assert ENEMIES[GREMLIN_WIZARD.key] is GREMLIN_WIZARD
    tokens = mechanic_tokens(GREMLIN_WIZARD)
    assert sum(t.kind == 22 for t in tokens) == 2
    assert any(t.kind == 23 for t in tokens)
    assert sum(t.effect_type == EffectType.DEAL_DAMAGE
               and t.target == Target.ALL_PLAYERS
               and t.resource == Resource.PLAYER_HP
               and t.amount == math.log1p(3) for t in tokens) == 1
    assert GREMLIN_WIZARD.scripted_moves[1].effects[0].target == Target.ALL_PLAYERS


def test_gremlin_wizard_blast_uses_block_before_hp():
    state = new_game(deck=(), enemy=GREMLIN_WIZARD)
    charged = step(state, EndTurn())
    charged.block = 3
    blocked = step(charged, EndTurn())
    assert (blocked.player_hp, blocked.block) == (state.player_hp, 0)
    unblocked = step(blocked, EndTurn())
    assert unblocked.player_hp == state.player_hp - 3
