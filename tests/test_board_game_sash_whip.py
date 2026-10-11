import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Stance, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, SASH_WHIP


@pytest.mark.parametrize(("card", "starting", "damage", "weak"), (
    (SASH_WHIP, Stance.NEUTRAL, 2, 0),
    (SASH_WHIP, Stance.WRATH, 3, 0),
    (SASH_WHIP, Stance.CALM, 2, 1),
    (SASH_WHIP.upgraded(), Stance.CALM, 2, 2),
))
def test_sash_whip_applies_weak_only_in_calm(card, starting, damage, weak):
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=2)
    state.hand = [card.key]
    state.stance = starting
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.enemy_weak, played.stance) == (
        10 - damage, weak, starting)


def test_sash_whip_variants_encode_damage_and_calm_condition():
    for card in (SASH_WHIP, SASH_WHIP.upgraded()):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert [token.effect_type for token in tokens if token.kind == 5] == [
            EffectType.DEAL_DAMAGE, EffectType.APPLY_WEAK]
        assert any(token.kind == 72 and token.resource == Resource.PLAYER_STANCE
                   and token.stance == Stance.CALM for token in tokens)
