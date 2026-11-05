from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EnemyDefinition, PlayCard, Resource,
                           Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, DAGGER_SPRAY


def test_dagger_spray_hits_all_enemies_twice():
    state = new_game(deck=(DAGGER_SPRAY.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (28, 2)


def test_upgraded_dagger_spray_hits_three_times_and_consumes_vulnerable_once():
    upgraded = DAGGER_SPRAY.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    state.enemy_vulnerable = 1
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_vulnerable) == (24, 0)


def test_dagger_spray_repeats_area_hits_through_each_enemys_block():
    for card, hits in ((DAGGER_SPRAY, 2), (DAGGER_SPRAY.upgrade, 3)):
        state = new_game(deck=(), cards=CARDS, enemies=(
            EnemyDefinition("first", 8, 0), EnemyDefinition("second", 8, 0)))
        state.hand = [card.key]
        state.enemy_block = 1
        result = step(state, PlayCard(0))
        assert [enemy.hp for enemy in result.enemy_members] == [9 - hits, 8 - hits]
        assert [enemy.block for enemy in result.enemy_members] == [0, 0]

        effects = [token for token in mechanic_tokens(card) if token.kind == 5]
        assert len(effects) == hits
        assert all(token.effect_type == EffectType.DEAL_DAMAGE and
                   token.target == Target.ALL_ENEMIES and
                   token.resource == Resource.ENEMY_HP and
                   token.amount == log1p(1) for token in effects)
