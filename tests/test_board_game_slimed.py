from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardKind, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, SLIMED
from spire_rl.game.definitions import CardTag


def test_slimed_costs_one_energy_to_purge():
    state = new_game(deck=(SLIMED.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.energy == 2
    assert SLIMED.key not in result.hand + result.draw_pile + result.discard_pile
    assert result.exhaust_pile == []
    assert SLIMED.kind == CardKind.STATUS and not SLIMED.is_skill
    assert mechanic_tokens(SLIMED)[1].card_kind == CardKind.STATUS
    assert any(token.card_tag == CardTag.BOARD_GAME_STATUS for token in mechanic_tokens(SLIMED))
