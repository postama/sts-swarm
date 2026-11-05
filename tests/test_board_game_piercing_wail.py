from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EnemyDefinition, PlayCard, Resource,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, PIERCING_WAIL
from spire_rl.game.definitions import Target


def test_piercing_wail_blocks_weakens_all_enemies_and_exhausts():
    state = new_game(deck=(PIERCING_WAIL.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.block, result.enemy_weak, result.energy) == (1, 1, 2)
    assert PIERCING_WAIL.effects[1].target == Target.ALL_ENEMIES
    assert result.exhaust_pile == [PIERCING_WAIL.key]


def test_upgraded_piercing_wail_grants_three_block():
    upgraded = PIERCING_WAIL.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.block, result.enemy_weak) == (3, 1)


def test_piercing_wail_weakens_each_living_enemy_and_encodes_effect_order():
    for card, block in ((PIERCING_WAIL, 1), (PIERCING_WAIL.upgrade, 3)):
        state = new_game(deck=(), cards=CARDS, enemies=(
            EnemyDefinition("first", 10, 0), EnemyDefinition("second", 10, 0)))
        state.hand = [card.key]
        state.player_dexterity = 1
        state.enemy_members[1].weak = 1
        result = step(state, PlayCard(0))
        assert result.block == block + 1
        assert [enemy.weak for enemy in result.enemy_members] == [1, 2]
        assert result.exhaust_pile == [card.key]

        effects = [token for token in mechanic_tokens(card) if token.kind == 5]
        assert [token.effect_type for token in effects] == [
            EffectType.GAIN_BLOCK, EffectType.APPLY_WEAK]
        assert [token.target for token in effects] == [Target.SELF, Target.ALL_ENEMIES]
        assert [token.resource for token in effects] == [
            Resource.PLAYER_BLOCK, Resource.ENEMY_WEAK]
        assert [token.amount for token in effects] == [log1p(block), log1p(1)]
