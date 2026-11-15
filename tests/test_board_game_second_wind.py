from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, SECOND_WIND


def test_second_wind_exhausts_non_attacks_and_gains_block_for_each():
    for card, expected_block in ((SECOND_WIND, 2), (SECOND_WIND.upgraded(), 4)):
        state = new_game(deck=(card.key, "BGStrike_R", "BGInjury", "BGDefend_R"),
                         cards=CARDS, hand_size=4)
        state.hand = [card.key, "BGStrike_R", "BGInjury", "BGDefend_R"]
        result = step(state, PlayCard(0))
        assert result.hand == ["BGStrike_R"]
        assert result.exhaust_pile == ["BGInjury", "BGDefend_R"]
        assert result.block == expected_block
        assert result.energy == state.energy - 1


def test_second_wind_no_non_attacks_gains_no_block():
    state = new_game(deck=(SECOND_WIND.key, "BGStrike_R"), cards=CARDS, hand_size=2)
    state.hand = [SECOND_WIND.key, "BGStrike_R"]
    result = step(state, PlayCard(0))
    assert result.hand == ["BGStrike_R"]
    assert result.block == 0


def test_second_wind_counts_sentinel_exhaust_and_grants_its_energy():
    for card, expected_block in ((SECOND_WIND, 2), (SECOND_WIND.upgrade, 4)):
        state = new_game(deck=(), cards=CARDS)
        state.hand = [card.key, "BGSentinel", "BGInjury", "BGStrike_R"]

        result = step(state, PlayCard(0))
        assert result.hand == ["BGStrike_R"]
        assert result.exhaust_pile == ["BGSentinel", "BGInjury"]
        assert result.block == expected_block
        assert result.energy == state.energy - 1 + 2


def test_second_wind_encoder_links_exhaust_count_to_block():
    for card in (SECOND_WIND, SECOND_WIND.upgraded()):
        effects = [token for token in mechanic_tokens(card) if token.effect_type]
        assert [token.effect_type for token in effects] == [
            EffectType.EXHAUST_NON_ATTACK_HAND, EffectType.GAIN_BLOCK_PER_HAND_EXHAUSTED]
        assert effects[1].resource == Resource.HAND_CARDS_EXHAUSTED
        assert effects[1].snapshot_before_effects == 1
