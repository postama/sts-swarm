from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, HEADBUTT


def test_headbutt_deals_damage_and_moves_chosen_discard_to_draw_top():
    for card, damage in ((HEADBUTT, 2), (HEADBUTT.upgraded(), 3)):
        state = new_game(deck=(card.key, "BGStrike_R", "BGDefend_R"),
                         cards=CARDS, hand_size=3)
        state.hand = [card.key]
        state.discard_pile = ["BGStrike_R", "BGDefend_R"]
        state.draw_pile = []
        action = PlayCard(0, discard_index=0)
        assert action in legal_actions(state)
        result = step(state, action)
        assert result.enemy_hp == state.enemy_hp - damage
        assert result.draw_pile == ["BGStrike_R"]
        assert result.discard_pile == ["BGDefend_R", card.key]
        assert result.energy == state.energy - 1


def test_headbutt_with_empty_discard_still_deals_damage():
    state = new_game(deck=(HEADBUTT.key,), cards=CARDS, hand_size=1)
    state.hand = [HEADBUTT.key]
    state.discard_pile = []
    result = step(state, PlayCard(0))
    assert result.enemy_hp == state.enemy_hp - 2
    assert result.draw_pile == []


def test_replayed_headbutt_cannot_put_itself_on_draw_pile():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10)
    state.hand = [HEADBUTT.key]
    state.discard_pile = []
    state.attack_replays = 1

    result = step(state, PlayCard(0))
    assert result.enemy_hp == 6
    assert result.draw_pile == []
    assert result.discard_pile == [HEADBUTT.key]


def test_headbutt_encoder_preserves_effect_order_and_discard_source():
    for card in (HEADBUTT, HEADBUTT.upgraded()):
        effects = [token for token in mechanic_tokens(card) if token.effect_type]
        assert [token.effect_type for token in effects] == [
            EffectType.DEAL_DAMAGE, EffectType.MOVE_CHOSEN_DISCARD_TO_DRAW_TOP]
        assert effects[1].resource == Resource.DISCARD_PILE_CARDS
