from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import ENTRENCH
from spire_rl.game.content.board_game.cards.entrench import UPGRADED


def test_entrench_doubles_block_and_exhausts():
    state = new_game(deck=(ENTRENCH.key,), cards={ENTRENCH.key: ENTRENCH}, hand_size=1)
    state.block = 3
    result = step(state, PlayCard(0))
    assert (result.block, result.exhaust_pile) == (6, [ENTRENCH.key])


def test_upgraded_entrench_returns_to_discard():
    assert ENTRENCH.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    state.block = 2
    result = step(state, PlayCard(0))
    assert (result.block, result.discard_pile) == (4, [UPGRADED.key])


def test_source_entrench_doubles_current_block_without_dexterity_bonus():
    state = new_game(deck=(ENTRENCH.key,), cards={ENTRENCH.key: ENTRENCH},
                     hand_size=1)
    state.block = 4
    state.player_dexterity = 2
    result = step(state, PlayCard(0))
    assert (result.block, result.energy) == (8, 2)

    for card in (ENTRENCH, UPGRADED):
        assert any(token.kind == 5
                   and token.effect_type == EffectType.DOUBLE_BLOCK
                   and token.target == Target.SELF
                   and token.resource == Resource.PLAYER_BLOCK
                   for token in mechanic_tokens(card))
