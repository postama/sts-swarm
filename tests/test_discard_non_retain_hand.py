import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, Resource, Target, new_game
from spire_rl.game.content.board_game.powers.after_image import POWER as AFTER_IMAGE
from spire_rl.game.engine import _resolve


RETAINED = CardDefinition("kept", 2, (), retain=True)
CHEAP = CardDefinition("discarded_cost_one", 1, (), on_manual_discard_effects=(
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),))
EXPENSIVE = CardDefinition("discarded_cost_two", 2, (), on_manual_discard_effects=(
    Effect(EffectType.GAIN_ENERGY, 1, Target.SELF),))
DISCARD = Effect(EffectType.DISCARD_NON_RETAIN_HAND, 0, Target.SELF)


def test_non_retain_discard_orders_by_cost_and_fires_discard_hooks_once():
    state = new_game(deck=(), cards={card.key: card for card in (RETAINED, CHEAP, EXPENSIVE)},
                     enemy_hp=20, enemy_attack=0)
    state.hand = [RETAINED.key, CHEAP.key, EXPENSIVE.key]
    state.energy = 0
    state.player_power_definitions[AFTER_IMAGE.key] = AFTER_IMAGE
    state.power_stacks[AFTER_IMAGE.key] = 1
    _resolve(state, DISCARD)
    assert state.hand == [RETAINED.key]
    assert state.discard_pile == [EXPENSIVE.key, CHEAP.key]
    assert (state.energy, state.block, state.cards_discarded_this_turn) == (1, 3, 2)


def test_non_retain_discard_encodes_card_zone_flow():
    card = CardDefinition("source", 0, (DISCARD,))
    tokens = mechanic_tokens(card)
    assert any(token.effect_type == EffectType.DISCARD_NON_RETAIN_HAND for token in tokens)
    assert any(token.kind == 92 and token.resource == Resource.HAND_CARDS for token in tokens)
    assert any(token.kind == 93 and token.resource == Resource.DISCARD_PILE_CARDS
               for token in tokens)
    with pytest.raises(ValueError):
        Effect(EffectType.DISCARD_NON_RETAIN_HAND, 1, Target.SELF)
