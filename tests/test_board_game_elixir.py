import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, PlayCard, Resource, UsePotion,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.potions import ELIXIR, POTIONS


def test_elixir_exhausts_up_to_three_chosen_cards():
    assert POTIONS[ELIXIR.key] is ELIXIR
    state = new_game(deck=("BGStrike_R",) * 4, cards=CARDS,
                     hand_size=4, potions=(ELIXIR,))
    assert UsePotion(0, (0, 1, 2)) in legal_actions(state)
    assert UsePotion(0, (0, 1, 2, 3)) not in legal_actions(state)
    result = step(state, UsePotion(0, (0, 1, 2)))
    assert len(result.hand) == 1
    assert result.exhaust_pile == ["BGStrike_R"] * 3
    assert result.energy == state.energy
    assert result.potions == []


def test_elixir_exhaust_triggers_feel_no_pain():
    state = new_game(deck=("BGFeel No Pain", "BGStrike_R", "BGStrike_R"),
                     cards=CARDS, hand_size=3, potions=(ELIXIR,))
    after_power = step(state, PlayCard(state.hand.index("BGFeel No Pain")))
    result = step(after_power, UsePotion(0, (0, 1)))
    assert result.block == 2
    assert any(token.effect_type == EffectType.EXHAUST_CHOSEN_CARDS
               and token.resource == Resource.HAND_CARDS
               and token.amount == math.log1p(3)
               for token in mechanic_tokens(ELIXIR))


def test_elixir_allows_fewer_than_three_chosen_cards():
    state = new_game(deck=("BGStrike_R",) * 2, cards=CARDS,
                     hand_size=2, potions=(ELIXIR,), enemy_attack=0)
    assert UsePotion(0, ()) in legal_actions(state)
    assert UsePotion(0, (0,)) in legal_actions(state)
    assert UsePotion(0, (0, 1)) in legal_actions(state)
    after = step(state, UsePotion(0, (1,)))
    assert after.hand == ["BGStrike_R"]
    assert after.exhaust_pile == ["BGStrike_R"]
    assert after.potions == []
