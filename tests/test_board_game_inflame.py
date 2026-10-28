from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import INFLAME, STRIKE_RED
from spire_rl.game.content.board_game.cards.inflame import UPGRADED


def test_inflame_grants_permanent_strength_to_later_attacks():
    cards = {card.key: card for card in (INFLAME, STRIKE_RED)}
    state = new_game(deck=tuple(cards), cards=cards, hand_size=2)
    state = step(state, PlayCard(state.hand.index(INFLAME.key)))
    assert (state.player_strength, state.energy) == (1, 1)
    assert (state.active_powers, state.discard_pile) == ([INFLAME.key], [])
    state = step(state, PlayCard(state.hand.index(STRIKE_RED.key)))
    assert state.enemy_hp == 28


def test_upgraded_inflame_costs_one():
    assert INFLAME.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.player_strength, result.energy) == (1, 2)
    assert result.active_powers == [UPGRADED.key]


def test_inflame_variants_encode_the_same_strength_effect():
    assert INFLAME.power and UPGRADED.power
    assert (INFLAME.cost, UPGRADED.cost) == (2, 1)
    for card in (INFLAME, UPGRADED):
        effect = next(token for token in mechanic_tokens(card) if token.effect_type)
        assert effect.effect_type == EffectType.GAIN_STRENGTH
        assert effect.target == Target.SELF
        assert effect.resource == Resource.PLAYER_STRENGTH
