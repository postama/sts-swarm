from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, PlayCard, Resource, Target,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, TRUE_GRIT


def test_true_grit_and_upgrade_gain_block_and_exhaust_one_card():
    for card, expected_block in ((TRUE_GRIT, 1), (TRUE_GRIT.upgraded(), 2)):
        state = new_game(deck=(card.key, "BGInjury", "BGStrike_R"),
                         cards=CARDS, hand_size=3)
        card_index = state.hand.index(card.key)
        remaining = [key for index, key in enumerate(state.hand) if index != card_index]
        injury_index = remaining.index("BGInjury")
        action = PlayCard(card_index, hand_indices=(injury_index,))
        assert action in legal_actions(state)
        assert PlayCard(card_index) not in legal_actions(state)
        result = step(state, action)
        assert result.block == expected_block
        assert result.exhaust_pile == ["BGInjury"]
        assert result.hand == ["BGStrike_R"]


def test_true_grit_exhaust_triggers_feel_no_pain():
    state = new_game(deck=("BGFeel No Pain", TRUE_GRIT.key, "BGInjury"),
                     cards=CARDS, hand_size=3)
    after_power = step(state, PlayCard(state.hand.index("BGFeel No Pain")))
    grit_index = after_power.hand.index(TRUE_GRIT.key)
    result = step(after_power, PlayCard(grit_index, hand_indices=(0,)))
    assert result.block == 2
    assert result.exhaust_pile == ["BGInjury"]


def test_true_grit_encoder_has_block_and_exact_selection():
    for card in (TRUE_GRIT, TRUE_GRIT.upgraded()):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.GAIN_BLOCK
                   and token.target == Target.ANY_PLAYER
                   and token.resource == Resource.PLAYER_BLOCK
                   for token in tokens)
        assert any(token.effect_type == EffectType.EXHAUST_CHOSEN_CARDS
                   and token.target == Target.SELF
                   and token.min_chosen_cards > 0 for token in tokens)
