import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, UNLOAD


@pytest.mark.parametrize("key,shiv_bonus,remaining_hp", (
    ("BGUnload", 1, 19), ("BGUnload+", 2, 17),
))
def test_unload_hits_then_spends_shivs_with_bonus_damage(key, shiv_bonus, remaining_hp):
    assert CARDS[key].effects[1].amount == shiv_bonus
    state = new_game(deck=(), cards=CARDS, enemy_hp=30, enemy_attack=0)
    state.hand = [key]
    state.shivs = 2
    state.player_strength = 1
    state.shiv_damage_bonus = 1
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.shivs, result.energy) == (
        remaining_hp, 0, state.energy - 1)
    assert (result.attacks_played_this_turn, result.cards_played_this_turn) == (3, 1)


def test_unload_without_shivs_only_deals_base_attack():
    state = new_game(deck=(), cards=CARDS, enemy_hp=30, enemy_attack=0)
    state.hand = ["BGUnload"]
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.shivs) == (28, 0)


def test_unload_registered_and_encodes_spent_shivs():
    assert CARDS[UNLOAD.key] is UNLOAD
    assert CARDS[UNLOAD.upgrade.key] is UNLOAD.upgrade
    for card in (UNLOAD, UNLOAD.upgrade):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.THROW_ALL_SHIVS and
                   token.resource == Resource.SHIVS for token in tokens)
        assert sum(token.effect_type == EffectType.DEAL_DAMAGE for token in tokens) == 2
