import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Target, Trigger, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.enemies import ENEMIES, ORB_WALKER_VARIANTS
from spire_rl.game.content.board_game.enemies.orb_walker import make_orb_walker


@pytest.mark.parametrize("pattern,claw_index,laser_index", (("23", 0, 1), ("32", 1, 0)))
def test_orb_walker_claw_and_laser_moves_with_end_round_strength(pattern, claw_index, laser_index):
    enemy = make_orb_walker(pattern)
    state = new_game(deck=(), cards=CARDS, enemy=enemy)
    assert (state.enemy_hp, state.enemy_power_stacks) == (22, {"BGOrbWalkerPower": 1})

    claw = state.clone()
    claw.enemy_move_index = claw_index
    claw = step(claw, EndTurn())
    assert (claw.player_hp, claw.enemy_strength) == (28, 2)

    laser = state.clone()
    laser.enemy_move_index = laser_index
    laser = step(laser, EndTurn())
    assert (laser.player_hp, laser.enemy_strength, laser.hand.count("BGDazed")) == (
        27, 1, 1)


def test_orb_walker_variants_encode_die_moves_and_power_trigger():
    assert {enemy.key for enemy in ORB_WALKER_VARIANTS} == {
        "BGOrb Walker_23", "BGOrb Walker_32"}
    for enemy in ORB_WALKER_VARIANTS:
        assert ENEMIES[enemy.key] is enemy
        tokens = mechanic_tokens(enemy)
        assert sum(token.kind == 4 and token.probability == 0.5
                   for token in tokens) == 2
        assert any(token.trigger == Trigger.ENEMY_TURN_END for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_STRENGTH
                   and token.target == Target.ENEMY for token in tokens)
        assert any(token.effect_type == EffectType.ADD_TO_DRAW_TOP for token in tokens)


def test_orb_walker_rejects_non_encounter_pattern():
    with pytest.raises(ValueError, match="encounter pattern"):
        make_orb_walker("22")
