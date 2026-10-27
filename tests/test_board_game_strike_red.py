import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_RED


def test_ironclad_strike_base_card():
    state = new_game(deck=(STRIKE_RED.key,), cards=CARDS, hand_size=1)
    next_state = step(state, PlayCard(0))
    assert (STRIKE_RED.cost, next_state.enemy_hp, next_state.energy) == (1, 29, 2)


def test_upgraded_ironclad_strike_deals_two_damage():
    upgraded = STRIKE_RED.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (28, 2)


def test_ironclad_strike_strength_and_block_use_shared_damage_rules():
    state = new_game(deck=(STRIKE_RED.key,), cards=CARDS, hand_size=1,
                     enemy_hp=10)
    state.player_strength = 1
    state.enemy_block = 1
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_block) == (9, 0)


def test_ironclad_strike_and_upgrade_encode_enemy_hp_damage():
    for card, amount in ((STRIKE_RED, 1), (STRIKE_RED.upgraded(), 2)):
        assert any(token.effect_type == EffectType.DEAL_DAMAGE
                   and token.target == Target.ENEMY
                   and token.resource == Resource.ENEMY_HP
                   and token.amount == math.log1p(amount)
                   for token in mechanic_tokens(card))
