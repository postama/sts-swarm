import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import (BASH, CARDS, DEFEND_WATCHER,
                                                    HALT, INJURY, PROTECT, STRIKE_WATCHER,
                                                    TACTICIAN, VAULT)


@pytest.mark.parametrize(("card", "energy"), (
    (VAULT, 5), (VAULT.upgraded(), 6),
))
def test_vault_discards_non_retained_then_draws_and_gains_energy(card, energy):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key, PROTECT.key, TACTICIAN.key, DEFEND_WATCHER.key]
    state.draw_pile = [STRIKE_WATCHER.key] * 5
    played = step(state, PlayCard(0))
    assert played.hand == [PROTECT.key] + [STRIKE_WATCHER.key] * 5
    assert played.discard_pile == [DEFEND_WATCHER.key]
    assert played.exhaust_pile == [TACTICIAN.key, card.key]
    assert played.cards_discarded_this_turn == 2
    assert played.energy == energy


def test_vault_encoder_preserves_discard_draw_energy_order_and_upgrade_cost():
    for card, cost in ((VAULT, 3), (VAULT.upgraded(), 2)):
        assert CARDS[card.key] is card
        assert card.exhaust
        tokens = mechanic_tokens(card)
        effects = [token.effect_type for token in tokens if token.effect_type]
        assert effects[:3] == [EffectType.DISCARD_NON_RETAIN_HAND,
                               EffectType.DRAW_CARDS, EffectType.GAIN_ENERGY]
        assert any(token.kind == 3 and token.resource == Resource.ENERGY
                   and token.amount == pytest.approx(math.log1p(cost))
                   for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_ENERGY
                   and token.target == Target.SELF for token in tokens)


def test_vault_discards_non_retained_cards_in_descending_cost_order():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [VAULT.key, HALT.key, STRIKE_WATCHER.key,
                  PROTECT.key, BASH.key]
    state.draw_pile = [INJURY.key] * 5

    played = step(state, PlayCard(0))

    assert played.hand == [PROTECT.key] + [INJURY.key] * 5
    assert played.discard_pile == [BASH.key, STRIKE_WATCHER.key, HALT.key]
    assert played.exhaust_pile == [VAULT.key]
