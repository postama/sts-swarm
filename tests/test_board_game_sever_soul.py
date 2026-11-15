import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, SEVER_SOUL


def test_sever_soul_deals_damage_then_exhausts_chosen_cards():
    for card, damage, selected in ((SEVER_SOUL, 3, (0,)),
                                    (SEVER_SOUL.upgraded(), 4, (0, 1))):
        state = new_game(deck=(card.key, "BGSentinel", "BGInjury"),
                         cards=CARDS, hand_size=3)
        state.hand = [card.key, "BGSentinel", "BGInjury"]
        action = PlayCard(0, hand_indices=selected)
        assert action in legal_actions(state)
        assert PlayCard(0) not in legal_actions(state)
        result = step(state, action)
        assert result.enemy_hp == state.enemy_hp - damage
        assert result.exhaust_pile == ["BGSentinel", "BGInjury"][:len(selected)]
        assert result.energy == state.energy - 2 + 2


def test_upgraded_sever_soul_can_exhaust_only_one_card():
    card = SEVER_SOUL.upgraded()
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [card.key, "BGInjury"]
    result = step(state, PlayCard(0, hand_indices=(0,)))
    assert (result.enemy_hp, result.exhaust_pile) == (26, ["BGInjury"])


def test_sever_soul_encoder_keeps_damage_then_exhaust_order():
    for card, damage, maximum in ((SEVER_SOUL, 3, 1),
                                  (SEVER_SOUL.upgraded(), 4, 2)):
        assert CARDS[card.key] is card
        effects = [token for token in mechanic_tokens(card) if token.effect_type]
        assert [token.effect_type for token in effects] == [
            EffectType.DEAL_DAMAGE, EffectType.EXHAUST_CHOSEN_CARDS]
        assert effects[1].min_chosen_cards > 0
        assert effects[0].amount == math.log1p(damage)
        assert effects[1].amount == math.log1p(maximum)
