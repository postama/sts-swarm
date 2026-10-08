import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, GO_FOR_THE_EYES


@pytest.mark.parametrize("roll,expected_weak", [(1, 0), (3, 0), (4, 1), (6, 1)])
def test_go_for_the_eyes_weakens_only_on_high_roll(roll, expected_weak):
    state = new_game(deck=(GO_FOR_THE_EYES.key,), cards=CARDS, hand_size=1)
    state.hand = [GO_FOR_THE_EYES.key]
    state.enemy_roll = roll
    result = step(state, PlayCard(0))
    assert result.enemy_hp == state.enemy_hp - 1
    assert result.enemy_weak == expected_weak
    assert result.energy == state.energy


@pytest.mark.parametrize("roll", [1, 3, 4, 6])
def test_upgraded_go_for_the_eyes_always_weakens(roll):
    card = GO_FOR_THE_EYES.upgraded()
    state = new_game(deck=(card.key,), cards=CARDS, hand_size=1)
    state.hand = [card.key]
    state.enemy_roll = roll
    result = step(state, PlayCard(0))
    assert result.enemy_hp == state.enemy_hp - 1
    assert result.enemy_weak == 1


def test_go_for_the_eyes_encoder_records_high_roll_condition():
    for card, conditional in ((GO_FOR_THE_EYES, True),
                              (GO_FOR_THE_EYES.upgraded(), False)):
        effects = [token for token in mechanic_tokens(card) if token.effect_type]
        assert [token.effect_type for token in effects] == [
            EffectType.DEAL_DAMAGE, EffectType.APPLY_WEAK]
        assert bool(effects[1].enemy_roll_condition) is conditional
        assert (effects[1].min_enemy_roll > 0) is conditional
