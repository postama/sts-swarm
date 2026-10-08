from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import ALL_FOR_ONE, CARDS


def test_all_for_one_damages_then_returns_zero_cost_discard_cards():
    for card, damage in ((ALL_FOR_ONE, 2), (ALL_FOR_ONE.upgraded(), 3)):
        state = new_game(deck=(card.key, "BGZap+", "BGDefend_B"),
                         cards=CARDS, hand_size=3)
        state.hand = [card.key]
        state.discard_pile = ["BGZap+", "BGDefend_B"]
        result = step(state, PlayCard(0))
        assert result.enemy_hp == state.enemy_hp - damage
        assert result.hand == ["BGZap+"]
        assert result.discard_pile == ["BGDefend_B", card.key]
        assert result.energy == state.energy - 2


def test_all_for_one_with_empty_discard_still_deals_damage():
    state = new_game(deck=(ALL_FOR_ONE.key,), cards=CARDS, hand_size=1)
    state.hand = [ALL_FOR_ONE.key]
    result = step(state, PlayCard(0))
    assert result.enemy_hp == state.enemy_hp - 2
    assert result.hand == []


def test_all_for_one_encoder_links_discard_resource_after_damage():
    for card in (ALL_FOR_ONE, ALL_FOR_ONE.upgraded()):
        effects = [t for t in mechanic_tokens(card) if t.effect_type]
        assert [t.effect_type for t in effects] == [
            EffectType.DEAL_DAMAGE, EffectType.MOVE_MATCHING_COST_DISCARD_TO_HAND]
        assert effects[1].resource == Resource.DISCARD_PILE_CARDS
