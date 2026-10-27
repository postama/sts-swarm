import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, EffectType, EndTurn, PlayCard,
                           Resource, Trigger, legal_actions, new_game, step)
from spire_rl.game.content.board_game.relics import LANTERN, RELICS


def test_lantern_grants_one_energy_only_on_first_turn():
    first = new_game(relics=(LANTERN,))
    assert first.energy == 4
    assert step(first, EndTurn()).energy == 3


def test_lantern_first_turn_energy_makes_four_cost_card_playable():
    expensive = CardDefinition("lantern-four-cost", 4, ())
    state = new_game(deck=(expensive.key,), cards={expensive.key: expensive},
                     hand_size=1, relics=(LANTERN,), enemy_attack=0)
    assert PlayCard(0) in legal_actions(state)
    second = step(state, EndTurn())
    second.hand = [expensive.key]
    assert PlayCard(0) not in legal_actions(second)


def test_lantern_encoder_keeps_first_turn_energy_relationship():
    assert RELICS[LANTERN.key] is LANTERN
    tokens = mechanic_tokens(LANTERN)
    assert any(token.trigger == Trigger.FIRST_TURN_START for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_ENERGY
               and token.resource == Resource.ENERGY
               and token.amount == math.log1p(1) for token in tokens)
