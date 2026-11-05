"""Doppelganger base and upgrade against the pinned board-game source."""

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, PlayCard, Resource,
                           UsePotion, UseShiv, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import (CARDS, DOPPELGANGER,
                                                     SHIV_SURROGATE)
from spire_rl.game.content.board_game.potions import CUNNING_POTION


def test_doppelganger_copies_last_attack_at_chosen_cost_and_exhausts():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [DOPPELGANGER.key, "BGStrike_G", "BGDeflect"]
    assert not any(isinstance(action, PlayCard) and action.hand_index == 0
                   for action in legal_actions(state))
    struck = step(state, PlayCard(1))
    deflected = step(struck, PlayCard(1))
    assert PlayCard(0, x_energy=0) in legal_actions(deflected)
    assert PlayCard(0, x_energy=1) in legal_actions(deflected)
    assert PlayCard(0, x_energy=2) not in legal_actions(deflected)
    copied = step(deflected, PlayCard(0, x_energy=1))
    assert (copied.enemy_hp, copied.block, copied.energy) == (18, 1, 1)
    assert copied.exhaust_pile == [DOPPELGANGER.key]
    assert not any("#doppelganger-copy" in key for key in copied.cards)


def test_upgraded_doppelganger_copies_skill_and_goes_to_discard():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = ["BGDeflect", DOPPELGANGER.upgrade.key]
    first = step(state, PlayCard(0))
    copied = step(first, PlayCard(0, x_energy=0))
    assert copied.block == 2
    assert copied.energy == state.energy
    assert copied.discard_pile == ["BGDeflect", DOPPELGANGER.upgrade.key]
    assert copied.exhaust_pile == []


def test_doppelganger_registered_and_encodes_history_and_energy():
    assert CARDS[DOPPELGANGER.key] is DOPPELGANGER
    assert CARDS[DOPPELGANGER.upgrade.key] is DOPPELGANGER.upgrade
    assert DOPPELGANGER.exhaust and not DOPPELGANGER.upgrade.exhaust
    resources = {token.resource for token in mechanic_tokens(DOPPELGANGER)
                 if token.effect_type == EffectType.PLAY_COPY_LAST_CARD_AT_X_COST}
    assert resources == {Resource.CARDS_PLAYED_THIS_TURN, Resource.ENERGY}


def test_doppelganger_uses_latest_card_matching_chosen_cost():
    state = new_game(deck=(), cards=CARDS, enemy_hp=30, enemy_attack=0)
    state.energy = 10
    state.hand = ["BGStrike_G", "BGDeflect", "BGBash", DOPPELGANGER.key]
    played = step(step(step(state, PlayCard(0)), PlayCard(0)), PlayCard(0))
    assert PlayCard(0, x_energy=0) in legal_actions(played)
    assert PlayCard(0, x_energy=1) in legal_actions(played)
    assert PlayCard(0, x_energy=2) in legal_actions(played)

    copied_zero = step(played, PlayCard(0, x_energy=0))
    copied_one = step(played, PlayCard(0, x_energy=1))
    copied_two = step(played, PlayCard(0, x_energy=2))
    assert copied_zero.block == played.block + 1
    assert copied_zero.enemy_hp == played.enemy_hp
    assert copied_one.enemy_hp == played.enemy_hp - 2
    assert copied_two.enemy_hp == played.enemy_hp - 4
    assert [copy.energy for copy in (copied_zero, copied_one, copied_two)] == [
        played.energy, played.energy - 1, played.energy - 2]


def test_doppelganger_can_copy_a_played_shiv_without_spending_a_token():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [DOPPELGANGER.key]
    state.shivs = 1
    thrown = step(state, UseShiv())
    assert PlayCard(0, x_energy=0) in legal_actions(thrown)
    copied = step(thrown, PlayCard(0, x_energy=0))
    assert (copied.enemy_hp, copied.shivs, copied.energy) == (18, 0, 3)
    assert not any("#doppelganger-copy" in key for key in copied.cards)
    assert any(token.kind == 311 for token in mechanic_tokens(SHIV_SURROGATE))
    assert any(token.kind == 32 for token in mechanic_tokens(SHIV_SURROGATE))
    assert SemanticEntityEncoder()(SHIV_SURROGATE).shape == (64,)


def test_doppelganger_can_copy_the_last_cunning_potion_shiv():
    state = new_game(deck=(), cards=CARDS, potions=(CUNNING_POTION,),
                     enemy_hp=20, enemy_attack=0)
    state.hand = [DOPPELGANGER.key]
    after = step(state, UsePotion(0))
    for _ in range(3):
        after = step(after, ChooseEnemyTarget(0))
    assert after.enemy_hp == 17
    assert PlayCard(0, x_energy=0) in legal_actions(after)
    copied = step(after, PlayCard(0, x_energy=0))
    assert (copied.enemy_hp, copied.shivs) == (16, 0)
