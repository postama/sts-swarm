from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardKind, EffectType, PlayCard, Resource, Trigger, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.definitions import CardTag


def test_void_card_auto_exhausts_on_draw_when_energy_is_available():
    state = new_game(deck=("BGVoidCard",), cards=CARDS, hand_size=1,
                     max_energy=1)
    assert state.energy == 0
    assert "BGVoidCard" not in state.hand
    assert "BGVoidCard" not in state.exhaust_pile
    assert state.cards_played_this_turn == 0


def test_void_card_stays_in_hand_if_energy_is_unavailable():
    state = new_game(deck=("BGVoidCard", "BGVoidCard"), cards=CARDS,
                     hand_size=2, max_energy=1)
    assert state.energy == 0
    assert state.hand == ["BGVoidCard"]
    assert state.exhaust_pile == []


def test_void_card_can_be_played_to_exhaust_and_is_encoded():
    card = CARDS["BGVoidCard"]
    state = new_game(deck=("BGStrike_R",), cards=CARDS, hand_size=1)
    state.hand = [card.key]
    result = step(state, PlayCard(0))
    assert result.energy == state.energy - 1
    assert card.key not in result.hand + result.exhaust_pile
    tokens = mechanic_tokens(card)
    assert card.kind == CardKind.STATUS and not card.is_skill
    assert tokens[1].card_kind == CardKind.STATUS
    assert any(token.card_tag == CardTag.BOARD_GAME_STATUS for token in tokens)
    assert any(token.trigger == Trigger.CARD_DRAW for token in tokens)
    assert any(token.effect_type == EffectType.EXHAUST_DRAWN_CARD_IF_ENERGY
               and token.resource == Resource.ENERGY and token.amount > 0
               for token in tokens)
