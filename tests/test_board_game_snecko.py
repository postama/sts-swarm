import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           LockDieRoll, PlayCard, PotionDefinition,
                           SelectDieRoll, Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.enemies import ENEMIES
from spire_rl.game.content.board_game.enemies.snecko import ENEMY
from spire_rl.game.content.board_game.powers.confusion import POWER as CONFUSION


SELECT_DIE = PotionDefinition("select_die_fixture", (
    Effect(EffectType.SELECT_DIE_ROLL, 6, Target.SELF),
))
ZERO_COST = CardDefinition("zero_cost_fixture", 0, ())


@pytest.mark.parametrize("roll,confused_cost,damage", (
    (1, 2, 3), (2, 2, 3), (3, 1, 5), (4, 1, 5), (5, 3, 2), (6, 3, 2),
))
def test_snecko_die_sets_next_card_cost_before_attacking(roll, confused_cost, damage):
    state = new_game(deck=(), cards={ZERO_COST.key: ZERO_COST}, enemy=ENEMY,
                     potions=(SELECT_DIE,))
    state.hand = [ZERO_COST.key]
    assert state.enemy_hp == 23
    assert state.power_stacks[CONFUSION.key] == -1
    state = step(state, SelectDieRoll(roll))
    assert state.power_stacks[CONFUSION.key] == -1
    state = step(state, LockDieRoll())
    assert state.power_stacks[CONFUSION.key] == confused_cost
    assert state.enemy_attack == damage
    state = step(state, PlayCard(0))
    assert state.energy == 3 - confused_cost
    assert state.power_stacks[CONFUSION.key] == -1
    state = step(state, EndTurn())
    assert state.player_hp == 30 - damage
    if not state.die_roll_locked:
        state = step(state, LockDieRoll())
    assert state.power_stacks[CONFUSION.key] in (1, 2, 3)


def test_snecko_model_input_contains_die_faces_confusion_and_attacks():
    assert ENEMIES[ENEMY.key] is ENEMY
    tokens = mechanic_tokens(ENEMY)
    assert sum(token.kind == 14 for token in tokens) == 6
    assert sum(token.trigger == Trigger.DIE_LOCK and token.kind == 4
               for token in tokens) == 3
    assert sorted(token.amount for token in tokens
                  if token.effect_type == EffectType.APPLY_POWER
                  and token.target == Target.PLAYER) == [
                      -math.log1p(1), *(math.log1p(x) for x in (1, 2, 3))]
    assert SemanticEntityEncoder()(ENEMY).shape == (64,)
