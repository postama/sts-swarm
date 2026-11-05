from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EnemyDefinition, PlayCard, Resource,
                           Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, FLASH_OF_STEEL


def test_flash_of_steel_deals_damage_draws_and_exhausts():
    state = new_game(deck=(FLASH_OF_STEEL.key,) * 2, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy, len(result.hand)) == (29, 3, 1)
    assert result.exhaust_pile == [FLASH_OF_STEEL.key]


def test_upgraded_flash_of_steel_does_not_exhaust():
    upgraded = FLASH_OF_STEEL.upgraded()
    state = new_game(deck=(upgraded.key,) * 2, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.enemy_hp == 29
    assert result.hand == [upgraded.key]
    assert result.discard_pile == [upgraded.key]
    assert result.exhaust_pile == []


def test_flash_of_steel_targets_one_enemy_then_draws_and_encodes_order():
    for card in (FLASH_OF_STEEL, FLASH_OF_STEEL.upgraded()):
        state = new_game(deck=(), cards=CARDS, enemies=(
            EnemyDefinition("first", 8, 0), EnemyDefinition("second", 8, 0)))
        state.hand = [card.key]
        state.draw_pile = ["BGStrike_W"]
        result = step(state, PlayCard(0, enemy_index=1))
        assert [enemy.hp for enemy in result.enemy_members] == [8, 7]
        assert result.hand == ["BGStrike_W"]
        effects = [t for t in mechanic_tokens(card) if t.kind == 5]
        assert [t.effect_type for t in effects] == [
            EffectType.DEAL_DAMAGE, EffectType.DRAW_CARDS]
        assert [t.target for t in effects] == [Target.ENEMY, Target.SELF]
        assert [t.resource for t in effects] == [
            Resource.ENEMY_HP, Resource.DRAW_PILE_CARDS]
        assert [t.amount for t in effects] == [log1p(1), log1p(1)]
