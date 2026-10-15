"""Doppelganger base and upgrade against the pinned board-game source."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, DOPPELGANGER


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
