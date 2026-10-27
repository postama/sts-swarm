import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_WATCHER


def test_strike_watcher():
    state = new_game(deck=(STRIKE_WATCHER.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert STRIKE_WATCHER.cost == 1
    assert result.enemy_hp == 29
    assert result.energy == 2


def test_upgraded_watcher_strike_deals_two_damage():
    upgraded = STRIKE_WATCHER.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (28, 2)


def test_watcher_strike_upgrade_adds_damage_before_block_and_encodes_hp():
    upgraded = STRIKE_WATCHER.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1,
                     enemy_hp=10)
    state.enemy_block = 1
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_block) == (9, 0)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ENEMY
               and token.resource == Resource.ENEMY_HP
               and token.amount == math.log1p(2)
               for token in mechanic_tokens(upgraded))
