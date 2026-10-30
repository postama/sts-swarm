from spire_rl.encoding.entity_encoder import mechanic_tokens
import math

from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CAPACITOR, CARDS, ZAP
from spire_rl.game.content.board_game.orbs import LIGHTNING


def test_capacitor_adds_persistent_slots_and_is_a_power():
    assert CARDS["BGCapacitor"] is CAPACITOR
    assert CARDS["BGCapacitor+"] is CAPACITOR.upgrade
    for card, increase in ((CAPACITOR, 2), (CAPACITOR.upgrade, 3)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1, orb_slots=3)
        result = step(state, PlayCard(0))
        assert result.orb_slots == 3 + increase
        assert result.active_powers == [card.key]
        assert result.discard_pile == []


def test_capacitor_encodes_power_and_slot_increase():
    tokens = mechanic_tokens(CAPACITOR)
    assert any(token.effect_type == EffectType.INCREASE_ORB_SLOTS
               and token.resource == Resource.ORB_SLOTS
               and token.amount == math.log1p(2) for token in tokens)
    assert any(token.kind == 13 for token in tokens)


def test_capacitor_expands_full_orb_row_without_evoking_existing_orbs():
    state = new_game(deck=(), cards=CARDS, orb_slots=3, enemy_attack=0)
    state.orbs = [LIGHTNING, LIGHTNING, LIGHTNING]
    state.hand = [CAPACITOR.key, ZAP.key, ZAP.key]
    expanded = step(state, PlayCard(0))
    assert (expanded.orb_slots, len(expanded.orbs)) == (5, 3)
    with_four = step(expanded, PlayCard(0))
    with_five = step(with_four, PlayCard(0))
    assert len(with_five.orbs) == 5
    assert with_five.enemy_hp == state.enemy_hp
