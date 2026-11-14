import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EndTurn,
                           EnemyDefinition, PlayCard, Resource, Target,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, CONCLUDE, DEFEND_WATCHER
from spire_rl.game.content.board_game.powers import CONCLUSION


@pytest.mark.parametrize(("card", "hits"), (
    (CONCLUDE, 2), (CONCLUDE.upgraded(), 3),
))
def test_conclude_hits_separately_then_blocks_card_play(card, hits):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key, DEFEND_WATCHER.key]
    state.enemy_block = 1
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    played = step(pending, ChooseEnemyTarget(0))
    assert (played.enemy_block, played.enemy_hp) == (0, 20 - (hits - 1))
    assert played.energy == 2
    assert played.power_stacks[CONCLUSION.key] == 1
    assert not any(isinstance(action, PlayCard) for action in legal_actions(played))
    assert EndTurn() in legal_actions(played)
    assert CONCLUSION.key not in step(played, EndTurn()).power_stacks


def test_conclude_encoder_shows_each_hit_and_play_restriction():
    for card, hits in ((CONCLUDE, 2), (CONCLUDE.upgraded(), 3)):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert sum(token.effect_type == EffectType.DEAL_DAMAGE
                   and token.target == Target.CHOSEN_ENEMY_ROW
                   and token.resource == Resource.ENEMY_HP
                   for token in tokens) == hits
        assert sum(token.kind == 314 for token in tokens) == hits - 1
        assert any(token.effect_type == EffectType.APPLY_POWER for token in tokens)
        assert any(token.kind == 89 for token in tokens)


def test_conclude_reuses_one_row_for_hits_then_prevents_more_cards():
    enemies = tuple(EnemyDefinition(f"conclude-{index}", 8, 0)
                    for index in range(4))
    for card, hits in ((CONCLUDE, 2), (CONCLUDE.upgrade, 3)):
        state = new_game(deck=(), cards=CARDS, enemies=enemies,
                         enemy_rows=(0, 1, 1, 2), boss_enemy_index=3)
        state.hand = [card.key, DEFEND_WATCHER.key]
        state.enemy_members[1].block = 1
        pending = step(state, PlayCard(0))
        assert legal_actions(pending) == (
            ChooseEnemyTarget(0), ChooseEnemyTarget(1), ChooseEnemyTarget(3))
        played = step(pending, ChooseEnemyTarget(1))
        assert not played.pending_enemy_target_effects
        assert [enemy.hp for enemy in played.enemy_members] == [
            8, 9 - hits, 8 - hits, 8 - hits]
        assert played.power_stacks[CONCLUSION.key] == 1
        assert EndTurn() in legal_actions(played)
        assert not any(isinstance(action, PlayCard) for action in legal_actions(played))
