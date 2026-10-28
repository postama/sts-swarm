from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import DODGE_AND_ROLL
from spire_rl.game.content.board_game.cards.dodge_and_roll import UPGRADED


def test_dodge_and_roll_gains_two_separate_block():
    assert len(DODGE_AND_ROLL.effects) == 2
    state = new_game(deck=(DODGE_AND_ROLL.key,), cards={DODGE_AND_ROLL.key: DODGE_AND_ROLL},
                     hand_size=1)
    assert step(state, PlayCard(0)).block == 2


def test_upgraded_dodge_and_roll_gains_three():
    assert DODGE_AND_ROLL.upgraded() is UPGRADED
    assert len(UPGRADED.effects) == 3
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    assert step(state, PlayCard(0)).block == 3


def test_source_dodge_and_roll_keeps_independent_any_player_block_grants():
    for card, count in ((DODGE_AND_ROLL, 2), (UPGRADED, 3)):
        state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1)
        state.player_dexterity = 1
        assert step(state, PlayCard(0)).block == 2 * count
        block_tokens = [token for token in mechanic_tokens(card)
                        if token.kind == 5]
        assert len(block_tokens) == count
        assert all(token.effect_type == EffectType.GAIN_BLOCK
                   and token.target == Target.ANY_PLAYER
                   and token.resource == Resource.PLAYER_BLOCK
                   for token in block_tokens)
