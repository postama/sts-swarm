from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardKind, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS


def test_writhe_costs_one_energy_and_exhausts_when_played():
    writhe = CARDS["BGWrithe"]
    assert writhe.cost == 1
    assert writhe.effects == ()
    state = new_game(deck=(writhe.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.energy == state.energy - 1
    assert result.enemy_hp == state.enemy_hp
    assert writhe.key not in result.hand
    assert writhe.key in result.exhaust_pile
    assert writhe.kind == CardKind.CURSE and not writhe.is_skill
    assert mechanic_tokens(writhe)[1].card_kind == CardKind.CURSE
