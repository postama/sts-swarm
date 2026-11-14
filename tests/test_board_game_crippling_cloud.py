from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EnemyDefinition,
                           PlayCard, Resource, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CRIPPLING_CLOUD
from spire_rl.game.content.board_game.cards.crippling_cloud import UPGRADED
from spire_rl.game.definitions import Target


def test_crippling_cloud_poison_weak_and_exhaust():
    assert all(effect.target == Target.CHOSEN_ENEMY_ROW
               for effect in CRIPPLING_CLOUD.effects)
    state = new_game(deck=(CRIPPLING_CLOUD.key,), cards={CRIPPLING_CLOUD.key: CRIPPLING_CLOUD},
                     hand_size=1)
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    result = step(pending, ChooseEnemyTarget(0))
    assert (result.enemy_poison, result.enemy_weak, result.exhaust_pile) == (
        1, 1, [CRIPPLING_CLOUD.key]
    )


def test_upgraded_crippling_cloud_applies_two_poison():
    assert CRIPPLING_CLOUD.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(step(state, PlayCard(0)), ChooseEnemyTarget(0))
    assert (result.enemy_poison, result.enemy_weak) == (2, 1)


def test_crippling_cloud_applies_poison_then_weak_to_chosen_row_and_boss():
    for card, poison in ((CRIPPLING_CLOUD, 1), (UPGRADED, 2)):
        state = new_game(deck=(), cards={card.key: card}, enemies=(
            EnemyDefinition("first", 10, 0), EnemyDefinition("second", 10, 0),
            EnemyDefinition("third", 10, 0), EnemyDefinition("boss", 10, 0)),
            enemy_rows=(0, 1, 1, 2), boss_enemy_index=3)
        state.hand = [card.key]
        state.enemy_members[1].poison = 2
        pending = step(state, PlayCard(0))
        assert legal_actions(pending) == (
            ChooseEnemyTarget(0), ChooseEnemyTarget(1), ChooseEnemyTarget(3))
        result = step(pending, ChooseEnemyTarget(1))
        assert not result.pending_enemy_target_effects
        assert [(enemy.poison, enemy.weak) for enemy in result.enemy_members] == [
            (0, 0), (2 + poison, 1), (poison, 1), (poison, 1)]
        assert result.energy == state.energy - 2
        assert result.exhaust_pile == [card.key]

        effects = [token for token in mechanic_tokens(card) if token.kind == 5]
        assert [token.effect_type for token in effects] == [
            EffectType.APPLY_POISON, EffectType.APPLY_WEAK]
        assert [token.resource for token in effects] == [
            Resource.ENEMY_POISON, Resource.ENEMY_WEAK]
        assert [token.target for token in effects] == [
            Target.CHOSEN_ENEMY_ROW, Target.CHOSEN_ENEMY_ROW]
        assert [token.amount for token in effects] == [log1p(poison), log1p(1)]
        assert any(token.kind == 314 and token.resource == Resource.ENEMY_ROW
                   for token in mechanic_tokens(card))
