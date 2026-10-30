from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, SCRAPE


def test_scrape_returns_only_zero_cost_top_discard_after_damage():
    for card, damage in ((SCRAPE, 2), (SCRAPE.upgraded(), 3)):
        state = new_game(deck=(card.key, "BGDefend_B", "BGStrike_B+"),
                         cards=CARDS, hand_size=3)
        state.hand = [card.key]
        state.discard_pile = ["BGDefend_B", "BGStrike_B+"]
        result = step(state, PlayCard(0))
        assert result.enemy_hp == state.enemy_hp - damage
        assert result.hand == ["BGStrike_B+"]
        assert result.discard_pile == ["BGDefend_B", card.key]


def test_scrape_does_not_return_deeper_zero_cost_card():
    state = new_game(deck=(SCRAPE.key, "BGDefend_B", "BGStrike_B+"),
                     cards=CARDS, hand_size=3)
    state.hand = [SCRAPE.key]
    state.discard_pile = ["BGStrike_B+", "BGDefend_B"]
    result = step(state, PlayCard(0))
    assert result.hand == []
    assert result.discard_pile == ["BGStrike_B+", "BGDefend_B", SCRAPE.key]


def test_scrape_encoder_records_damage_before_top_discard_check():
    for card in (SCRAPE, SCRAPE.upgraded()):
        effects = [t for t in mechanic_tokens(card) if t.effect_type]
        assert [t.effect_type for t in effects] == [
            EffectType.DEAL_DAMAGE, EffectType.MOVE_TOP_DISCARD_IF_COST_TO_HAND]
        assert effects[1].resource == Resource.DISCARD_PILE_CARDS
        assert any(t.resource == Resource.PRINTED_CARD_COST for t in mechanic_tokens(card))


def test_scrape_ignores_top_discard_discounted_to_zero():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [SCRAPE.key]
    state.discard_pile = ["BGStreamline"]
    state.active_powers = ["first-power", "second-power"]

    result = step(state, PlayCard(0))

    assert result.hand == []
    assert result.discard_pile == ["BGStreamline", SCRAPE.key]
    assert result.enemy_hp == state.enemy_hp - 2
