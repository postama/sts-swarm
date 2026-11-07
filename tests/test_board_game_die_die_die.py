from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EnemyDefinition,
                           PlayCard, Resource, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import DIE_DIE_DIE
from spire_rl.game.content.board_game.cards.die_die_die import UPGRADED
from spire_rl.game.definitions import Target


def test_die_die_die_damages_chosen_row_and_exhausts():
    assert DIE_DIE_DIE.effects[0].target == Target.CHOSEN_ENEMY_ROW
    state = new_game(deck=(DIE_DIE_DIE.key,), cards={DIE_DIE_DIE.key: DIE_DIE_DIE}, hand_size=1)
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    result = step(pending, ChooseEnemyTarget(0))
    assert (result.enemy_hp, result.exhaust_pile) == (27, [DIE_DIE_DIE.key])


def test_upgraded_die_die_die_deals_four():
    assert DIE_DIE_DIE.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    assert step(step(state, PlayCard(0)), ChooseEnemyTarget(0)).enemy_hp == 26


def test_die_die_die_hits_chosen_row_and_boss_with_normal_attack_scaling():
    for card, damage in ((DIE_DIE_DIE, 3), (UPGRADED, 4)):
        enemies = tuple(EnemyDefinition(f"die-{index}", 10, 0)
                        for index in range(4))
        state = new_game(deck=(), cards={card.key: card}, enemies=enemies,
                         enemy_rows=(0, 0, 1, 2), boss_enemy_index=3)
        state.hand = [card.key]
        state.player_strength = 1
        state.enemy_block = 1
        pending = step(state, PlayCard(0))
        assert legal_actions(pending) == (
            ChooseEnemyTarget(0), ChooseEnemyTarget(2), ChooseEnemyTarget(3))
        result = step(pending, ChooseEnemyTarget(0))
        assert [enemy.hp for enemy in result.enemy_members] == [
            10 - damage, 10 - damage - 1, 10, 10 - damage - 1]
        assert result.exhaust_pile == [card.key]
        assert result.energy == state.energy - 1

        effect = next(token for token in mechanic_tokens(card)
                      if token.kind == 5 and token.effect_type == EffectType.DEAL_DAMAGE)
        assert effect.target == Target.CHOSEN_ENEMY_ROW
        assert effect.resource == Resource.ENEMY_HP
        assert effect.amount == log1p(damage)
