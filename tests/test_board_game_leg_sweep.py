from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, EnemyDefinition, PlayCard,
                           Resource, Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, LEG_SWEEP


def test_leg_sweep_blocks_and_weakens_enemy():
    state = new_game(deck=(LEG_SWEEP.key,), cards=CARDS,
                     enemy_attack=5, hand_size=1)
    played = step(state, PlayCard(0))
    assert (played.block, played.enemy_weak, played.energy) == (3, 1, 1)
    result = step(played, EndTurn())
    assert result.player_hp == state.player_hp - 1


def test_upgraded_leg_sweep_grants_four_block():
    upgraded = LEG_SWEEP.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.block, result.enemy_weak) == (4, 1)


def test_leg_sweep_targets_one_enemy_and_scales_block_with_dexterity():
    for card, expected_block in ((LEG_SWEEP, 4), (LEG_SWEEP.upgrade, 5)):
        state = new_game(deck=(), cards=CARDS, enemies=(
            EnemyDefinition("first", 10, 0), EnemyDefinition("second", 10, 0)))
        state.hand = [card.key]
        state.player_dexterity = 1
        result = step(state, PlayCard(0, enemy_index=1))
        assert result.block == expected_block
        assert [enemy.weak for enemy in result.enemy_members] == [0, 1]
        assert result.energy == state.energy - 2

        effects = [token for token in mechanic_tokens(card) if token.kind == 5]
        assert [token.effect_type for token in effects] == [
            EffectType.GAIN_BLOCK, EffectType.APPLY_WEAK]
        assert [token.target for token in effects] == [Target.SELF, Target.ENEMY]
        assert [token.resource for token in effects] == [
            Resource.PLAYER_BLOCK, Resource.ENEMY_WEAK]
        assert [token.amount for token in effects] == [
            log1p(expected_block - 1), log1p(1)]
