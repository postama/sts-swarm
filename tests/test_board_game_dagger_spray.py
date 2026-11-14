from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EnemyDefinition,
                           PlayCard, Resource, Target, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, DAGGER_SPRAY


def test_dagger_spray_hits_chosen_row_twice():
    state = new_game(deck=(DAGGER_SPRAY.key,), cards=CARDS, hand_size=1)
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    result = step(pending, ChooseEnemyTarget(0))
    assert (result.enemy_hp, result.energy) == (28, 2)


def test_upgraded_dagger_spray_hits_three_times_and_consumes_vulnerable_once():
    upgraded = DAGGER_SPRAY.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    state.enemy_vulnerable = 1
    result = step(step(state, PlayCard(0)), ChooseEnemyTarget(0))
    assert (result.enemy_hp, result.enemy_vulnerable) == (24, 0)


def test_dagger_spray_repeats_hits_on_one_row_and_boss_through_block():
    for card, hits in ((DAGGER_SPRAY, 2), (DAGGER_SPRAY.upgrade, 3)):
        state = new_game(deck=(), cards=CARDS, enemies=(
            EnemyDefinition("first", 8, 0), EnemyDefinition("second", 8, 0),
            EnemyDefinition("third", 8, 0), EnemyDefinition("boss", 8, 0)),
            enemy_rows=(0, 1, 1, 2), boss_enemy_index=3)
        state.hand = [card.key]
        state.enemy_members[1].block = 1
        pending = step(state, PlayCard(0))
        assert legal_actions(pending) == (
            ChooseEnemyTarget(0), ChooseEnemyTarget(1), ChooseEnemyTarget(3))
        result = step(pending, ChooseEnemyTarget(1))
        assert not result.pending_enemy_target_effects
        assert [enemy.hp for enemy in result.enemy_members] == [
            8, 9 - hits, 8 - hits, 8 - hits]
        assert [enemy.block for enemy in result.enemy_members] == [0] * 4

        effects = [token for token in mechanic_tokens(card) if token.kind == 5]
        assert len(effects) == hits
        assert all(token.effect_type == EffectType.DEAL_DAMAGE and
                   token.target == Target.CHOSEN_ENEMY_ROW and
                   token.resource == Resource.ENEMY_HP and
                   token.amount == log1p(1) for token in effects)
        assert sum(token.kind == 314 for token in mechanic_tokens(card)) == hits - 1
