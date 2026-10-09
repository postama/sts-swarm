import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, SLICE


@pytest.mark.parametrize("key,base", (("BGSlice", 1), ("BGSlice+", 2)))
@pytest.mark.parametrize("shivs", (0, 1))
def test_slice_adds_damage_for_held_shiv_before_attack_modifiers(key, base, shivs):
    state = new_game(deck=(), cards=CARDS, enemy_hp=30, enemy_attack=0)
    state.hand = [key]
    state.shivs = shivs
    state.player_strength = 1
    state.enemy_vulnerable = 1
    state.enemy_block = 1
    result = step(state, PlayCard(0))
    expected_damage = 2 * (base + shivs + 1) - 1
    assert (result.enemy_hp, result.shivs, result.energy) == (
        30 - expected_damage, shivs, state.energy)
    assert (result.enemy_vulnerable, result.attacks_played_this_turn) == (0, 1)


def test_slice_registered_and_encodes_shiv_damage_bonus():
    assert CARDS[SLICE.key] is SLICE
    assert CARDS[SLICE.upgrade.key] is SLICE.upgrade
    for card in (SLICE, SLICE.upgrade):
        tokens = [token for token in mechanic_tokens(card) if token.effect_type]
        assert tokens[0].effect_type == EffectType.DEAL_DAMAGE
        assert tokens[0].resource == Resource.SHIVS
        assert tokens[0].bonus_if_shivs > 0
