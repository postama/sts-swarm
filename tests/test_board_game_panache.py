from math import log1p

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, ChooseEnemyTarget, EffectType, EndTurn,
                           EnemyDefinition, PlayCard, Target, Trigger, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, PANACHE
from spire_rl.game.content.board_game.powers import PANACHE as PANACHE_POWER


@pytest.mark.parametrize("card,damage", ((PANACHE, 3), (PANACHE.upgrade, 5)))
def test_panache_card_grants_power_and_fires_on_empty_hand(card, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key]
    powered = step(state, PlayCard(0))
    assert powered.energy == state.energy
    assert powered.active_powers == [card.key]
    assert powered.power_stacks[PANACHE_POWER.key] == damage
    pending = step(powered, EndTurn())
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    assert step(pending, ChooseEnemyTarget(0)).enemy_hp == 20 - damage


def test_panache_card_stacks_base_and_upgrade_damage():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [PANACHE.key, PANACHE.upgrade.key]
    powered = step(step(state, PlayCard(0)), PlayCard(0))
    assert powered.power_stacks[PANACHE_POWER.key] == 8
    assert step(step(powered, EndTurn()), ChooseEnemyTarget(0)).enemy_hp == 12


def test_panache_chooses_one_row_when_hand_is_empty():
    enemies = tuple(EnemyDefinition(f"panache-row-{index}", 10, 0)
                    for index in range(3))
    state = new_game(deck=(), cards=CARDS, enemies=enemies,
                     enemy_rows=(0, 1, 1))
    state.hand = [PANACHE.key]
    powered = step(state, PlayCard(0))
    pending = step(powered, EndTurn())
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    selected = step(pending, ChooseEnemyTarget(1))
    assert [member.hp for member in selected.enemy_members] == [10, 7, 7]


def test_panache_card_registered_and_exposes_end_turn_empty_hand_rule():
    assert CARDS[PANACHE.key] is PANACHE
    assert CARDS[PANACHE.upgrade.key] is PANACHE.upgrade
    for card, damage in ((PANACHE, 3), (PANACHE.upgrade, 5)):
        assert card.kind == CardKind.POWER
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_POWER
                   and token.amount == log1p(damage) for token in tokens)
        assert any(token.trigger == Trigger.END_TURN_BEFORE_CARDS for token in tokens)
        assert any(token.effect_type == EffectType.DEAL_DAMAGE
                   and token.hand_size_condition == 1
                   and token.target == Target.CHOSEN_ENEMY_ROW for token in tokens)
