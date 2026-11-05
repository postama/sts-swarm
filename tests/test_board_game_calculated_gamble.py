from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CALCULATED_GAMBLE, CARDS


def test_calculated_gamble_discards_hand_redraws_and_upgrades_exhaust():
    for card, exhausts in ((CALCULATED_GAMBLE, True),
                           (CALCULATED_GAMBLE.upgraded(), False)):
        state = new_game(deck=(card.key, *(["BGStrike_G"] * 6)),
                         cards=CARDS, hand_size=1)
        state.hand = [card.key, "BGStrike_G", "BGStrike_G"]
        state.draw_pile = ["BGStrike_G"] * 3
        state.discard_pile = []
        result = step(state, PlayCard(0))
        assert result.energy == state.energy
        assert result.hand == ["BGStrike_G", "BGStrike_G"]
        assert result.discard_pile[:2] == ["BGStrike_G", "BGStrike_G"]
        assert (card.key in result.exhaust_pile) is exhausts
        assert (card.key in result.discard_pile) is not exhausts


def test_calculated_gamble_encoder_links_hand_discard_and_draw():
    for card in (CALCULATED_GAMBLE, CALCULATED_GAMBLE.upgraded()):
        assert CARDS[card.key] is card
        token = next(t for t in mechanic_tokens(card)
                     if t.effect_type == EffectType.DISCARD_HAND_AND_DRAW)
        assert token.resource == Resource.HAND_CARDS


def test_calculated_gamble_resolves_discard_triggers_before_redrawing():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [CALCULATED_GAMBLE.key, "BGTactician", "BGStrike_G"]
    state.draw_pile = ["BGDefend_G", "BGStrike_G"]
    result = step(state, PlayCard(0))
    assert result.energy == state.energy + 2
    assert result.exhaust_pile == ["BGTactician", CALCULATED_GAMBLE.key]
    assert result.discard_pile == ["BGStrike_G"]
    assert result.hand == ["BGStrike_G", "BGDefend_G"]
