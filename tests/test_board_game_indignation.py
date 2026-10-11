import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Stance, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, INDIGNATION


@pytest.mark.parametrize(("starting", "energy"), (
    (Stance.NEUTRAL, 2), (Stance.CALM, 4),
))
def test_indignation_enters_wrath_if_not_already_there(starting, energy):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [INDIGNATION.key]
    state.stance = starting
    played = step(state, PlayCard(0))
    assert (played.stance, played.energy, played.enemy_vulnerable) == (
        Stance.WRATH, energy, 0)


@pytest.mark.parametrize("card", (INDIGNATION, INDIGNATION.upgraded()))
def test_indignation_applies_vulnerable_in_existing_wrath(card):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [card.key]
    state.stance = Stance.WRATH
    played = step(state, PlayCard(0))
    assert (played.stance, played.energy, played.enemy_vulnerable) == (
        Stance.WRATH, 2, 1)


def test_indignation_upgrade_encodes_area_target_and_opposite_conditions():
    for card, target in ((INDIGNATION, Target.ENEMY),
                         (INDIGNATION.upgraded(), Target.ALL_ENEMIES)):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert any(token.kind == 5 and token.effect_type == EffectType.APPLY_VULNERABLE
                   and token.target == target for token in tokens)
        assert any(token.kind == 72 and token.stance == Stance.WRATH for token in tokens)
        assert any(token.kind == 76 and token.stance == Stance.WRATH for token in tokens)
