import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EndTurn,
                           EnemyDefinition, PlayCard, Target, Trigger,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, OMEGA
from spire_rl.game.content.board_game.powers import OMEGA as OMEGA_POWER


@pytest.mark.parametrize(("card", "damage"), (
    (OMEGA, 5), (OMEGA.upgraded(), 6),
))
def test_omega_applies_power_and_damages_at_turn_end(card, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=30, enemy_attack=0)
    state.hand = [card.key]
    played = step(state, PlayCard(0))
    assert (played.energy, played.enemy_hp, played.power_stacks[OMEGA_POWER.key]) == (
        0, 30, damage)
    assert card.key in played.active_powers
    pending = step(played, EndTurn())
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    finished = step(pending, ChooseEnemyTarget(0))
    assert finished.enemy_hp == 30 - damage


def test_omega_chooses_one_row_before_enemy_turn():
    enemies = tuple(EnemyDefinition(f"omega-row-{index}", 10, 0)
                    for index in range(3))
    state = new_game(deck=(), cards=CARDS, enemies=enemies,
                     enemy_rows=(0, 1, 1))
    state.hand = [OMEGA.key]
    played = step(state, PlayCard(0))
    pending = step(played, EndTurn())
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    selected = step(pending, ChooseEnemyTarget(1))
    assert [member.hp for member in selected.enemy_members] == [10, 5, 5]


def test_omega_card_encodes_power_amount_and_end_turn_damage():
    for card, amount in ((OMEGA, 5), (OMEGA.upgraded(), 6)):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_POWER
                   and token.amount == pytest.approx(math.log1p(amount))
                   for token in tokens)
        assert any(token.trigger == Trigger.END_TURN_BEFORE_CARDS for token in tokens)
        assert any(token.effect_type == EffectType.DEAL_DAMAGE
                   and token.target == Target.CHOSEN_ENEMY_ROW for token in tokens)
