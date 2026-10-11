import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Stance, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, FEAR_NO_EVIL


@pytest.mark.parametrize(("card", "starting", "damage", "ending"), (
    (FEAR_NO_EVIL, Stance.NEUTRAL, 2, Stance.NEUTRAL),
    (FEAR_NO_EVIL, Stance.CALM, 2, Stance.CALM),
    (FEAR_NO_EVIL, Stance.WRATH, 3, Stance.CALM),
    (FEAR_NO_EVIL.upgraded(), Stance.NEUTRAL, 3, Stance.NEUTRAL),
    (FEAR_NO_EVIL.upgraded(), Stance.WRATH, 4, Stance.CALM),
))
def test_fear_no_evil_damage_and_conditional_stance(card, starting, damage, ending):
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [card.key]
    state.stance = starting
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.stance, played.energy) == (
        10 - damage, ending, 2)


def test_fear_no_evil_variants_encode_damage_before_wrath_conditional_calm():
    for card in (FEAR_NO_EVIL, FEAR_NO_EVIL.upgraded()):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        effects = [token.effect_type for token in tokens if token.kind == 5]
        assert effects == [EffectType.DEAL_DAMAGE, EffectType.CHANGE_STANCE]
        assert any(token.kind == 72 and token.resource == Resource.PLAYER_STANCE
                   and token.stance == Stance.WRATH for token in tokens)
        assert any(token.kind == 5 and token.effect_type == EffectType.CHANGE_STANCE
                   and token.stance == Stance.CALM for token in tokens)
