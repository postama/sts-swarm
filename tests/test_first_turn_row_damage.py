"""First-turn damage scaling is valid for a chosen enemy row."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseEnemyTarget, Effect, EffectType,
                           EnemyDefinition, PlayCard, Resource, Target,
                           new_game, step)


ROW_BONUS = CardDefinition("row-first-turn-bonus", 1, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.CHOSEN_ENEMY_ROW,
           bonus_on_first_turn=3),
))


def test_first_turn_bonus_applies_per_enemy_in_selected_row_and_boss():
    enemies = tuple(EnemyDefinition(f"row-bonus-{index}", 8, 0)
                    for index in range(4))
    for turn, damage in ((1, 5), (2, 2)):
        state = new_game(deck=(), cards={ROW_BONUS.key: ROW_BONUS},
                         enemies=enemies, enemy_rows=(0, 1, 1, 2),
                         boss_enemy_index=3)
        state.hand = [ROW_BONUS.key]
        state.turn = turn
        chosen = step(step(state, PlayCard(0)), ChooseEnemyTarget(1))
        assert [member.hp for member in chosen.enemy_members] == [
            8, 8 - damage, 8 - damage, 8 - damage]


def test_first_turn_row_bonus_is_encoded_with_turn_resource():
    token = next(token for token in mechanic_tokens(ROW_BONUS) if token.kind == 5)
    assert token.effect_type == EffectType.DEAL_DAMAGE
    assert token.target == Target.CHOSEN_ENEMY_ROW
    assert token.resource == Resource.TURN_NUMBER
    assert token.amount == math.log1p(2)
    assert token.bonus_on_first_turn == math.log1p(3)
