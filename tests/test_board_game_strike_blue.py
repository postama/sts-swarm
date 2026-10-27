import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_BLUE


def test_strike_blue():
    state = new_game(deck=(STRIKE_BLUE.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert STRIKE_BLUE.cost == 1
    assert result.enemy_hp == 29
    assert result.energy == 2


def test_upgraded_strike_blue_is_free():
    upgraded = STRIKE_BLUE.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (29, 3)


def test_defect_strike_upgrade_preserves_damage_and_typed_enemy_hp_input():
    upgraded = STRIKE_BLUE.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1,
                     enemy_hp=10)
    state.player_strength = 1
    state.enemy_block = 1
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_block, result.energy) == (9, 0, 3)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ENEMY
               and token.resource == Resource.ENEMY_HP
               and token.amount == math.log1p(1)
               for token in mechanic_tokens(upgraded))
