from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CAPACITOR, CARDS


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
    assert any(token.effect_type == EffectType.INCREASE_ORB_SLOTS for token in tokens)
    assert any(token.kind == 13 for token in tokens)
