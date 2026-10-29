import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import BEAM_CELL, CARDS


@pytest.mark.parametrize("roll,expected_vulnerable", [(1, 1), (3, 1), (4, 0), (6, 0)])
def test_beam_cell_applies_vulnerable_only_on_low_enemy_roll(roll, expected_vulnerable):
    state = new_game(deck=(BEAM_CELL.key,), cards=CARDS, hand_size=1)
    state.hand = [BEAM_CELL.key]
    state.enemy_roll = roll
    result = step(state, PlayCard(0))
    assert result.enemy_hp == state.enemy_hp - 1
    assert result.enemy_vulnerable == expected_vulnerable


@pytest.mark.parametrize("roll", [1, 3, 4, 6])
def test_upgraded_beam_cell_always_applies_vulnerable(roll):
    card = BEAM_CELL.upgraded()
    state = new_game(deck=(card.key,), cards=CARDS, hand_size=1)
    state.hand = [card.key]
    state.enemy_roll = roll
    result = step(state, PlayCard(0))
    assert result.enemy_hp == state.enemy_hp - 1
    assert result.enemy_vulnerable == 1


def test_beam_cell_encoder_keeps_damage_before_roll_condition():
    for card, conditional in ((BEAM_CELL, True), (BEAM_CELL.upgraded(), False)):
        effects = [token for token in mechanic_tokens(card) if token.effect_type]
        assert [token.effect_type for token in effects] == [
            EffectType.DEAL_DAMAGE, EffectType.APPLY_VULNERABLE]
        assert bool(effects[1].enemy_roll_condition) is conditional
        assert (effects[1].max_enemy_roll > 0) is conditional


def test_beam_cell_applies_vulnerable_after_a_blocked_attack():
    state = new_game(deck=(BEAM_CELL.key,), cards=CARDS, hand_size=1)
    state.hand = [BEAM_CELL.key]
    state.enemy_roll = 2
    state.enemy_block = 1
    result = step(state, PlayCard(0))
    assert result.enemy_hp == state.enemy_hp
    assert result.enemy_block == 0
    assert result.enemy_vulnerable == 1
