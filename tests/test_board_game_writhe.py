from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, EndTurn, PlayCard, Resource, legal_actions,
                           new_game, step)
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


def test_writhe_remains_in_draw_cycle_until_energy_is_paid():
    writhe = CARDS["BGWrithe"]
    state = new_game(deck=(writhe.key,), cards=CARDS, hand_size=1,
                     enemy_attack=0)
    state.energy = 0
    assert PlayCard(0) not in legal_actions(state)
    unspent = step(state, EndTurn())
    assert unspent.hand == [writhe.key]
    assert unspent.exhaust_pile == []
    removed = step(unspent, PlayCard(0))
    assert (removed.energy, removed.exhaust_pile) == (2, [writhe.key])
    tokens = mechanic_tokens(writhe)
    assert any(token.kind == 3 and token.resource == Resource.ENERGY
               for token in tokens)
    assert any(token.kind == 7 for token in tokens)
