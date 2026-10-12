"""Conjure Blade affects starter Strikes and stacks numerically."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, CardTag, Effect, EffectType,
                           PlayCard, Target, new_game, step)
from spire_rl.game.content.board_game.cards import STRIKE_RED
from spire_rl.game.content.board_game.powers import CONJURE_BLADE, POWERS
from spire_rl.game.engine import _resolve


OTHER_ATTACK = CardDefinition("test-nonstarter-attack", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),), card_kind=CardKind.ATTACK)


def test_conjure_blade_stacks_bonus_only_for_starter_strikes():
    cards = {card.key: card for card in (STRIKE_RED, OTHER_ATTACK)}
    state = new_game(deck=(), cards=cards, enemy_hp=20)
    _resolve(state, Effect(EffectType.APPLY_POWER, 3, Target.SELF,
                           power=CONJURE_BLADE))
    assert state.power_stacks[CONJURE_BLADE.key] == 3
    assert state.card_damage_bonuses[CardTag.STARTER_STRIKE] == 3
    state.hand = [STRIKE_RED.key, OTHER_ATTACK.key]
    after_strike = step(state, PlayCard(0))
    after_other = step(after_strike, PlayCard(0))
    assert after_strike.enemy_hp == 16
    assert after_other.enemy_hp == 15


def test_conjure_blade_power_encodes_starter_strike_damage_bonus():
    assert POWERS[CONJURE_BLADE.key] is CONJURE_BLADE
    tokens = mechanic_tokens(CONJURE_BLADE)
    assert any(token.effect_type == EffectType.GAIN_CARD_DAMAGE_BONUS
               and token.card_tag == CardTag.STARTER_STRIKE for token in tokens)
