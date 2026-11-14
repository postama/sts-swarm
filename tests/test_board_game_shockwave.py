from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EnemyDefinition,
                           PlayCard, Resource, Target, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import SHOCKWAVE
from spire_rl.game.content.board_game.cards.shockwave import UPGRADED


def test_shockwave_applies_weak_and_vulnerable_then_exhausts():
    state = new_game(deck=(SHOCKWAVE.key,), cards={SHOCKWAVE.key: SHOCKWAVE}, hand_size=1)
    result = step(step(state, PlayCard(0)), ChooseEnemyTarget(0))
    assert (result.enemy_weak, result.enemy_vulnerable, result.exhaust_pile) == (
        1, 1, [SHOCKWAVE.key]
    )


def test_upgraded_shockwave_applies_two_weak():
    assert SHOCKWAVE.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(step(state, PlayCard(0)), ChooseEnemyTarget(0))
    assert (result.enemy_weak, result.enemy_vulnerable) == (2, 1)


def test_shockwave_applies_vulnerable_then_weak_to_one_row_and_boss():
    enemies = tuple(EnemyDefinition(f"shockwave-{index}", 10, 0)
                    for index in range(4))
    for card, weak in ((SHOCKWAVE, 1), (UPGRADED, 2)):
        state = new_game(deck=(), cards={card.key: card}, enemies=enemies,
                         enemy_rows=(0, 1, 1, 2), boss_enemy_index=3)
        state.hand = [card.key]
        state.enemy_members[1].vulnerable = 1
        pending = step(state, PlayCard(0))
        assert legal_actions(pending) == (
            ChooseEnemyTarget(0), ChooseEnemyTarget(1), ChooseEnemyTarget(3))
        chosen = step(pending, ChooseEnemyTarget(1))
        assert not chosen.pending_enemy_target_effects
        assert [(enemy.vulnerable, enemy.weak)
                for enemy in chosen.enemy_members] == [
                    (0, 0), (2, weak), (1, weak), (1, weak)]
        assert chosen.exhaust_pile == [card.key]
        effects = [token for token in mechanic_tokens(card) if token.kind == 5]
        assert [token.effect_type for token in effects] == [
            EffectType.APPLY_VULNERABLE, EffectType.APPLY_WEAK]
        assert [token.target for token in effects] == [
            Target.CHOSEN_ENEMY_ROW, Target.CHOSEN_ENEMY_ROW]
        assert [token.resource for token in effects] == [
            Resource.ENEMY_VULNERABLE, Resource.ENEMY_WEAK]
        assert [token.amount for token in effects] == [log1p(1), log1p(weak)]
        assert any(token.kind == 314 and token.resource == Resource.ENEMY_ROW
                   for token in mechanic_tokens(card))
