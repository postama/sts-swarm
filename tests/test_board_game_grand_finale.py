import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EnemyDefinition, PlayCard, Resource,
                           Target, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, GRAND_FINALE


@pytest.mark.parametrize("key,damage", (("BGGrandFinale", 10), ("BGGrandFinale+", 12)))
def test_grand_finale_requires_empty_draw_pile_and_deals_damage(key, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [key]
    state.draw_pile = ["BGDefend_G"]
    assert PlayCard(0) not in legal_actions(state)
    state.draw_pile.clear()
    assert PlayCard(0) in legal_actions(state)
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    after = step(pending, ChooseEnemyTarget(0))
    assert (after.enemy_hp, after.energy) == (20 - damage, state.energy)


def test_grand_finale_is_registered_and_encodes_restriction():
    assert CARDS[GRAND_FINALE.key] is GRAND_FINALE
    assert CARDS[GRAND_FINALE.upgrade.key] is GRAND_FINALE.upgrade
    for card in (GRAND_FINALE, GRAND_FINALE.upgrade):
        tokens = mechanic_tokens(card)
        assert any(token.kind == 36 and token.resource == Resource.DRAW_PILE_CARDS
                   for token in tokens)
        assert any(token.effect_type == EffectType.DEAL_DAMAGE and
                   token.target == Target.CHOSEN_ENEMY_ROW and
                   token.resource == Resource.ENEMY_HP and
                   token.amount == math.log1p(12 if card is GRAND_FINALE.upgrade else 10)
                   for token in tokens)


@pytest.mark.parametrize("key,damage", (("BGGrandFinale", 10), ("BGGrandFinale+", 12)))
def test_grand_finale_hits_chosen_row_and_boss_with_strength_and_individual_block(key, damage):
    state = new_game(deck=(), cards=CARDS, enemies=(
        EnemyDefinition("first", 20, 0), EnemyDefinition("second", 20, 0),
        EnemyDefinition("third", 20, 0), EnemyDefinition("boss", 20, 0)),
        enemy_rows=(0, 1, 1, 2), boss_enemy_index=3)
    state.hand = [key]
    state.player_strength = 2
    state.enemy_members[1].block = 3
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (
        ChooseEnemyTarget(0), ChooseEnemyTarget(1), ChooseEnemyTarget(3))
    after = step(pending, ChooseEnemyTarget(1))
    assert [enemy.hp for enemy in after.enemy_members] == [
        20, 20 - (damage + 2 - 3), 20 - (damage + 2), 20 - (damage + 2)]
    assert [enemy.block for enemy in after.enemy_members] == [0, 0, 0, 0]
