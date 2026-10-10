from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, RECYCLE


def test_recycle_exhausts_chosen_card_and_gains_current_cost_energy():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [RECYCLE.key, "BGDefend_R", "BGImpervious"]
    state.energy = 1
    action = PlayCard(0, hand_indices=(1,))
    assert action in legal_actions(state)
    assert PlayCard(0) not in legal_actions(state)
    played = step(state, action)
    assert played.exhaust_pile == ["BGImpervious"]
    assert played.hand == ["BGDefend_R"]
    assert played.energy == 2  # 1 - 1 for Recycle + 2 for Impervious


def test_upgraded_recycle_doubles_energy_for_x_cost_card():
    upgraded = RECYCLE.upgraded()
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [upgraded.key, "BGWhirlwind"]
    state.energy = 2
    played = step(state, PlayCard(0, hand_indices=(0,)))
    assert played.exhaust_pile == ["BGWhirlwind"]
    assert played.energy == 4


def test_recycle_uses_shared_cost_energy_semantics():
    for card in (RECYCLE, RECYCLE.upgraded()):
        assert card.effects[0].type == EffectType.EXHAUST_CHOSEN_CARD_FOR_COST_ENERGY
        tokens = mechanic_tokens(card)
        assert any(token.kind == 56 for token in tokens)
        assert any(token.kind == 57 for token in tokens)
