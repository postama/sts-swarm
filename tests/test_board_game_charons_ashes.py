"""Charon's Ashes converts one chosen hand card into 2 Thorns damage."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseEnemyTarget, CopyDieAbility,
                           EffectType, EnemyDefinition, Resource, Target,
                           UseRelic, legal_actions, new_game, step)
from spire_rl.game.content.board_game.relics import CHARONS_ASHES, RELICS
from spire_rl.game.content.board_game.powers import TRIGGER_CHARONS_ASHES
from spire_rl.game.engine import _trigger
from spire_rl.game import Trigger, PlayCard


A = CardDefinition("ashes_test_a", 0, ())
B = CardDefinition("ashes_test_b", 0, ())
CARDS = {card.key: card for card in (A, B)}


def _state(roll: int):
    state = new_game(deck=(), cards=CARDS, relics=(CHARONS_ASHES,),
                     enemy_hp=20, enemy_attack=0)
    state.hand = [A.key, B.key]
    state.enemy_roll = roll
    state.die_roll_locked = True
    state.power_stacks.pop(TRIGGER_CHARONS_ASHES.key, None)
    state.player_power_definitions.pop(TRIGGER_CHARONS_ASHES.key, None)
    _trigger(state, Trigger.DIE_LOCK)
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
        assert legal_actions(used) == (ChooseEnemyTarget(0),)
        used = step(used, ChooseEnemyTarget(0))
        assert (used.enemy_block, used.enemy_hp) == (0, 19)
        assert used.relic_uses_this_turn == [1]
        assert not any(isinstance(action, UseRelic) for action in legal_actions(used))
        assert TRIGGER_CHARONS_ASHES.key not in used.power_stacks


def test_ashes_is_unavailable_on_other_rolls_or_without_a_hand_card():
    state = _state(3)
    assert not any(isinstance(action, UseRelic) for action in legal_actions(state))
    empty_hand = _state(1)
    empty_hand.hand.clear()
    assert not any(isinstance(action, UseRelic) for action in legal_actions(empty_hand))


def test_ashes_window_closes_when_card_played_before_using_relic():
    state = _state(1)
    played = step(state, PlayCard(0))
    assert TRIGGER_CHARONS_ASHES.key not in played.power_stacks
    assert UseRelic(0, (0,)) not in legal_actions(played)


def test_ashes_opportunity_matches_actual_start_roll():
    for seed in range(12):
        state = new_game(seed=seed, deck=(), cards=CARDS,
                         relics=(CHARONS_ASHES,))
        assert (TRIGGER_CHARONS_ASHES.key in state.power_stacks) == (
            state.enemy_roll in (1, 2))


def test_ashes_thorns_damage_ignores_strength_and_weak():
    state = _state(1)
    state.player_strength = 5
    state.player_weak = 2
    pending = step(state, UseRelic(0, (0,)))
    damaged = step(pending, ChooseEnemyTarget(0))
    assert damaged.enemy_hp == 18


def test_ashes_die_two_copy_uses_the_same_chosen_card_effects():
    state = _state(4)
    state.die_copy_two = True
    copied = step(state, CopyDieAbility(0, 0, (0,)))
    assert copied.exhaust_pile == [A.key]
    copied = step(copied, ChooseEnemyTarget(0))
    assert copied.enemy_hp == 18
    assert not copied.die_copy_two


def test_ashes_exhausts_card_then_chooses_a_living_enemy():
    state = new_game(seed=0, deck=(), cards=CARDS,
                     relics=(CHARONS_ASHES,),
                     enemies=(EnemyDefinition("first", 8, 0),
                              EnemyDefinition("second", 8, 0)))
    state.hand = [A.key]
    state.enemy_roll = 1
    state.die_roll_locked = True
    state.power_stacks.pop(TRIGGER_CHARONS_ASHES.key, None)
    state.player_power_definitions.pop(TRIGGER_CHARONS_ASHES.key, None)
    _trigger(state, Trigger.DIE_LOCK)
    pending = step(state, UseRelic(0, (0,)))
    assert pending.exhaust_pile == [A.key]
    assert set(legal_actions(pending)) == {ChooseEnemyTarget(0), ChooseEnemyTarget(1)}
    chosen = step(pending, ChooseEnemyTarget(1))
    assert (chosen.enemy_hp, chosen.enemy_members[1].hp) == (8, 6)


def test_ashes_is_registered_with_roll_exhaust_and_damage_inputs():
    assert RELICS[CHARONS_ASHES.key] is CHARONS_ASHES
    tokens = mechanic_tokens(CHARONS_ASHES)
    assert sum(token.kind == 104 and token.resource == Resource.DIE_ROLL
               for token in tokens) == 2
    assert any(token.effect_type == EffectType.EXHAUST_CHOSEN_CARDS
               for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.CHOSEN_ENEMY for token in tokens)
    assert any(token.kind == 103 for token in tokens)
    assert any(token.kind == 186 for token in tokens)
    assert sum(token.kind == 187 for token in tokens) == 2
