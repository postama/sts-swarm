"""Apotheosis's board-game power buffs only tagged starter cards."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardTag, Effect, EffectType, PlayCard,
                           Target, new_game, step)
from spire_rl.game.content.board_game.cards import DEFEND_RED, STRIKE_BLUE, STRIKE_RED
from spire_rl.game.content.board_game.powers import APOTHEOSIS, POWERS
from spire_rl.game.engine import _resolve


OTHER_BLOCK = CardDefinition("test-apotheosis-other-block", 0, (
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),))
OTHER_ATTACK = CardDefinition("test-apotheosis-other-attack", 0, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),))


def test_apotheosis_power_buffs_starter_damage_and_block_only():
    cards = {card.key: card for card in (
        STRIKE_RED, DEFEND_RED, OTHER_BLOCK, OTHER_ATTACK)}
    state = new_game(deck=(), cards=cards, enemy_hp=20)
    _resolve(state, Effect(EffectType.APPLY_POWER, 2, Target.SELF,
                           power=APOTHEOSIS))
    assert state.card_damage_bonuses[CardTag.STARTER_STRIKE] == 2
    assert state.card_block_bonuses[CardTag.STARTER_DEFEND] == 2
    state.hand = [STRIKE_RED.key, DEFEND_RED.key,
                  OTHER_BLOCK.key, OTHER_ATTACK.key]
    first = step(state, PlayCard(0))
    second = step(first, PlayCard(0))
    third = step(second, PlayCard(0))
    fourth = step(third, PlayCard(0))
    assert (first.enemy_hp, second.block, third.block, fourth.enemy_hp) == (
        17, 3, 5, 15)


def test_apotheosis_power_encodes_both_starter_tags():
    assert POWERS[APOTHEOSIS.key] is APOTHEOSIS
    tokens = mechanic_tokens(APOTHEOSIS)
    assert any(token.effect_type == EffectType.GAIN_CARD_DAMAGE_BONUS
               and token.card_tag == CardTag.STARTER_STRIKE for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_CARD_BLOCK_BONUS
               and token.card_tag == CardTag.STARTER_DEFEND for token in tokens)


def test_apotheosis_preserves_blue_strike_upgrade_damage_base():
    cards = {card.key: card for card in (STRIKE_BLUE.upgrade, STRIKE_RED.upgrade)}
    state = new_game(deck=(), cards=cards, enemy_hp=20)
    state.hand = [STRIKE_BLUE.upgrade.key, STRIKE_RED.upgrade.key]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF,
                           power=APOTHEOSIS))
    blue = step(state, PlayCard(0))
    red = step(blue, PlayCard(0))
    assert (blue.enemy_hp, red.enemy_hp) == (18, 15)
