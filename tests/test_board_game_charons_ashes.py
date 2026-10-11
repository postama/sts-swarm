"""Charon's Ashes converts one chosen hand card into 2 Thorns damage."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CopyDieAbility, EffectType, Resource,
                           UseRelic, legal_actions, new_game, step)
from spire_rl.game.content.board_game.relics import CHARONS_ASHES, RELICS


A = CardDefinition("ashes_test_a", 0, ())
B = CardDefinition("ashes_test_b", 0, ())
CARDS = {card.key: card for card in (A, B)}


def _state(roll: int):
    state = new_game(deck=(), cards=CARDS, relics=(CHARONS_ASHES,),
                     enemy_hp=20, enemy_attack=0)
    state.hand = [A.key, B.key]
    state.enemy_roll = roll
    state.die_roll_locked = True
    return state


def test_ashes_can_exhaust_either_card_once_on_roll_one_or_two():
    for roll in (1, 2):
        state = _state(roll)
        state.enemy_block = 1
        assert UseRelic(0, (0,)) in legal_actions(state)
        assert UseRelic(0, (1,)) in legal_actions(state)
        used = step(state, UseRelic(0, (1,)))
        assert used.exhaust_pile == [B.key]
        assert used.hand == [A.key]
        assert (used.enemy_block, used.enemy_hp) == (0, 19)
        assert used.relic_uses_this_turn == [1]
        assert not any(isinstance(action, UseRelic) for action in legal_actions(used))


def test_ashes_is_unavailable_on_other_rolls_or_without_a_hand_card():
    state = _state(3)
    assert not any(isinstance(action, UseRelic) for action in legal_actions(state))
    state.enemy_roll = 1
    state.hand = []
    assert not any(isinstance(action, UseRelic) for action in legal_actions(state))


def test_ashes_die_two_copy_uses_the_same_chosen_card_effects():
    state = _state(4)
    state.die_copy_two = True
    copied = step(state, CopyDieAbility(0, 0, (0,)))
    assert copied.exhaust_pile == [A.key]
    assert copied.enemy_hp == 18
    assert not copied.die_copy_two


def test_ashes_is_registered_with_roll_exhaust_and_damage_inputs():
    assert RELICS[CHARONS_ASHES.key] is CHARONS_ASHES
    tokens = mechanic_tokens(CHARONS_ASHES)
    assert sum(token.kind == 104 and token.resource == Resource.DIE_ROLL
               for token in tokens) == 2
    assert any(token.effect_type == EffectType.EXHAUST_CHOSEN_CARDS
               for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE for token in tokens)
    assert any(token.kind == 103 for token in tokens)
