from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, Resource, Trigger, UseRelic, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.relics import BLUE_CANDLE, DEAD_BRANCH, RELICS


def test_dead_branch_draws_for_each_card_in_exhaust_pile_once():
    assert RELICS[DEAD_BRANCH.key] is DEAD_BRANCH
    state = new_game(deck=("BGStrike_R",) * 5, cards=CARDS,
                     hand_size=3, relics=(BLUE_CANDLE, DEAD_BRANCH))
    after_exhaust = step(state, UseRelic(0, (0, 1)))
    assert len(after_exhaust.exhaust_pile) == 2
    after_draw = step(after_exhaust, UseRelic(1))
    assert len(after_draw.hand) == len(after_exhaust.hand) + 2
    assert not any(isinstance(action, UseRelic) and action.relic_index == 1
                   for action in legal_actions(after_draw))


def test_dead_branch_ignores_cards_that_purge_on_exhaust():
    state = new_game(deck=("BGDazed", "BGStrike_R", "BGStrike_R"),
                     cards=CARDS, hand_size=2,
                     relics=(BLUE_CANDLE, DEAD_BRANCH))
    state.hand = ["BGDazed", "BGStrike_R"]
    state.draw_pile = ["BGStrike_R"]
    after_exhaust = step(state, UseRelic(0, (0,)))
    assert after_exhaust.exhaust_pile == []
    after_draw = step(after_exhaust, UseRelic(1))
    assert after_draw.hand == after_exhaust.hand
    assert after_draw.draw_pile == after_exhaust.draw_pile
    assert not any(isinstance(action, UseRelic) and action.relic_index == 1
                   for action in legal_actions(after_draw))


def test_dead_branch_encoder_has_exhaust_pile_count_and_activation():
    tokens = mechanic_tokens(DEAD_BRANCH)
    assert any(token.trigger == Trigger.RELIC_ACTIVATE for token in tokens)
    assert any(token.effect_type == EffectType.DRAW_PER_EXHAUST_CARD
               and token.resource == Resource.EXHAUST_PILE_CARDS for token in tokens)
