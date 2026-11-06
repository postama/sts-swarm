import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, ReplayCard, new_game, step
from spire_rl.game.content.board_game.cards import BURST, CARDS, PERSEVERANCE


@pytest.mark.parametrize(("card", "retained", "dexterity", "block"), (
    (PERSEVERANCE, False, 0, 1),
    (PERSEVERANCE, True, 0, 3),
    (PERSEVERANCE.upgraded(), False, 0, 2),
    (PERSEVERANCE.upgraded(), True, 0, 4),
    (PERSEVERANCE, True, 1, 5),
    (PERSEVERANCE.upgraded(), True, 1, 6),
))
def test_perseverance_grants_extra_block_only_when_retained(
        card, retained, dexterity, block):
    state = new_game(deck=(card.key,), cards=CARDS,
                     enemy_attack=0, hand_size=1)
    if retained:
        state = step(state, EndTurn())
        assert state.hand == [card.key]
        assert state.retained_hand_indices == {0}
    state.player_dexterity = dexterity
    played = step(state, PlayCard(0))
    assert (played.block, played.energy) == (block, 2)


def test_perseverance_variants_encode_separate_retained_block_grant():
    for card in (PERSEVERANCE, PERSEVERANCE.upgraded()):
        assert CARDS[card.key] is card
        assert card.retain and card.is_skill
        tokens = mechanic_tokens(card)
        block_tokens = [token for token in tokens if token.kind == 5
                        and token.effect_type == EffectType.GAIN_BLOCK]
        assert len(block_tokens) == 2
        assert block_tokens[0].retained_last_turn_condition == 0
        assert block_tokens[1].retained_last_turn_condition == 1


@pytest.mark.parametrize(("retained", "expected"), ((False, 2), (True, 6)))
def test_perseverance_replay_rechecks_retained_condition(retained, expected):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [BURST.upgrade.key, PERSEVERANCE.key]
    state.retained_hand_indices = {1} if retained else set()
    burst = step(state, PlayCard(0))
    first = step(burst, PlayCard(0))
    assert first.pending_skill_replay == PERSEVERANCE.key
    replayed = step(first, ReplayCard())
    assert replayed.block == expected
