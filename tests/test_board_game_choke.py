import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, CHOKE


@pytest.mark.parametrize("key,base", (("BGChoke", 3), ("BGChoke+", 4)))
@pytest.mark.parametrize("weak,poison", ((0, 0), (2, 3)))
def test_choke_damage_scales_with_enemy_weak_and_poison(key, base, weak, poison):
    state = new_game(deck=(), cards=CARDS, enemy_hp=30, enemy_attack=0)
    state.hand = [key]
    state.enemy_weak = weak
    state.enemy_poison = poison
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (
        30 - base - weak - poison, state.energy - 2)
    assert (result.enemy_weak, result.enemy_poison) == (weak, poison)


def test_choke_registered_and_encodes_both_status_resources():
    assert CARDS[CHOKE.key] is CHOKE
    assert CARDS[CHOKE.upgrade.key] is CHOKE.upgrade
    for card in (CHOKE, CHOKE.upgrade):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.DEAL_DAMAGE for token in tokens)
        assert {token.resource for token in tokens if token.kind == 39} == {
            Resource.ENEMY_WEAK, Resource.ENEMY_POISON}
