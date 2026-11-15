import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Stance, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, EMPTY_MIND, INJURY


def test_empty_mind_draws_two_then_leaves_calm_and_refunds_energy():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.stance = Stance.CALM
    state.hand = [EMPTY_MIND.key]
    state.draw_pile = [INJURY.key, INJURY.key]
    played = step(state, PlayCard(0))
    assert (played.stance, played.energy, played.hand) == (
        Stance.NEUTRAL, 4, [INJURY.key, INJURY.key])


def test_upgraded_empty_mind_draws_three_and_exits_wrath():
    card = EMPTY_MIND.upgraded()
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.stance = Stance.WRATH
    state.hand = [card.key]
    state.draw_pile = [INJURY.key] * 3
    played = step(state, PlayCard(0))
    assert (played.stance, played.energy, played.hand) == (
        Stance.NEUTRAL, 2, [INJURY.key] * 3)


def test_empty_mind_variants_are_registered_and_encode_draw_before_stance():
    for card, draw_count in ((EMPTY_MIND, 2), (EMPTY_MIND.upgraded(), 3)):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        effects = [token.effect_type for token in tokens if token.kind == 5]
        assert effects == [EffectType.DRAW_CARDS, EffectType.CHANGE_STANCE]
        assert any(token.kind == 5 and token.effect_type == EffectType.DRAW_CARDS
                   and token.resource == Resource.DRAW_PILE_CARDS
                   and token.amount == math.log1p(draw_count) for token in tokens)
        stance_token = next(token for token in tokens
                            if token.effect_type == EffectType.CHANGE_STANCE)
        assert stance_token.stance == Stance.NEUTRAL
