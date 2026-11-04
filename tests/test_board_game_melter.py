from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, PlayCard, Resource,
                           new_game, step)
from spire_rl.game.content.board_game.cards import MELTER
from spire_rl.game.content.board_game.cards.melter import UPGRADED
from spire_rl.game.content.board_game.enemies import THE_GUARDIAN_VARIANTS
from spire_rl.game.content.board_game.powers import MODE_SHIFT


def test_melter_removes_block_before_attacking():
    state = new_game(deck=(MELTER.key,), cards={MELTER.key: MELTER}, hand_size=1)
    state.enemy_block = 4
    result = step(state, PlayCard(0))
    assert (result.enemy_block, result.enemy_hp, result.energy) == (0, state.enemy_hp - 2, 2)


def test_upgraded_melter_deals_three_damage():
    assert MELTER.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    state.enemy_block = 4
    result = step(state, PlayCard(0))
    assert (result.enemy_block, result.enemy_hp) == (0, state.enemy_hp - 3)


def test_melter_breaks_guardian_block_before_damage_and_changes_intent():
    state = new_game(deck=(MELTER.key,), cards={MELTER.key: MELTER},
                     hand_size=1, enemy=THE_GUARDIAN_VARIANTS[0],
                     player_hp=100)
    state = step(state, EndTurn())
    assert (state.enemy_block, state.enemy_move_index) == (5, 1)
    result = step(state, PlayCard(0))
    assert (result.enemy_block, result.enemy_hp) == (0, 38)
    assert result.enemy_forced_move_index == 2
    assert MODE_SHIFT.key not in result.enemy_power_stacks
    effects = [token for token in mechanic_tokens(MELTER)
               if token.effect_type in (EffectType.REMOVE_BLOCK,
                                        EffectType.DEAL_DAMAGE)]
    assert [token.effect_type for token in effects] == [
        EffectType.REMOVE_BLOCK, EffectType.DEAL_DAMAGE]
    assert [token.resource for token in effects] == [
        Resource.ENEMY_BLOCK, Resource.ENEMY_HP]
