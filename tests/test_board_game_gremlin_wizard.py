from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Target, new_game, step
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
               and t.target == Target.ALL_PLAYERS for t in tokens) == 1
    assert GREMLIN_WIZARD.scripted_moves[1].effects[0].target == Target.ALL_PLAYERS
