from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, HOLOGRAM


def test_hologram_blocks_and_returns_chosen_discard():
    for card, exhausted in ((HOLOGRAM, True), (HOLOGRAM.upgraded(), False)):
        state = new_game(deck=(card.key, "BGStrike_B", "BGDefend_B"),
                         cards=CARDS, hand_size=3)
        state.hand = [card.key]
        state.discard_pile = ["BGStrike_B", "BGDefend_B"]
        state.player_dexterity = 1
        action = PlayCard(0, discard_index=1)
        assert action in legal_actions(state)
        result = step(state, action)
        assert result.block == 2
        assert result.hand == ["BGDefend_B"]
        assert result.discard_pile == (["BGStrike_B"] if exhausted
                                       else ["BGStrike_B", card.key])
        assert result.exhaust_pile == ([card.key] if exhausted else [])
        assert result.energy == state.energy - 1


def test_hologram_with_empty_discard_still_blocks():
    state = new_game(deck=(HOLOGRAM.key,), cards=CARDS, hand_size=1)
    state.hand = [HOLOGRAM.key]
    result = step(state, PlayCard(0))
    assert result.block == 1
    assert result.hand == []
    assert result.exhaust_pile == [HOLOGRAM.key]


def test_hologram_encoder_marks_discard_choice_and_exhaust_upgrade():
    for card, exhaust in ((HOLOGRAM, True), (HOLOGRAM.upgraded(), False)):
        tokens = mechanic_tokens(card)
        effects = [t for t in tokens if t.effect_type]
        assert [t.effect_type for t in effects] == [
            EffectType.GAIN_BLOCK, EffectType.MOVE_CHOSEN_DISCARD_TO_HAND]
        assert effects[1].resource == Resource.DISCARD_PILE_CARDS
        assert any(t.kind == 7 for t in tokens) is exhaust
