"""Apotheosis raises starter Strike damage and Defend Block."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.cards import (APOTHEOSIS, CARDS,
                                                    DEFEND_RED, STRIKE_RED)
from spire_rl.game.content.board_game.powers import APOTHEOSIS as POWER


def test_apotheosis_and_upgrade_apply_same_power_at_different_cost():
    for card, cost in ((APOTHEOSIS, 2), (APOTHEOSIS.upgrade, 1)):
        assert card is not None and CARDS[card.key] is card
        state = new_game(deck=(), cards=CARDS, enemy_hp=20, max_energy=4)
        state.hand = [card.key, STRIKE_RED.key, DEFEND_RED.key]
        powered = step(state, PlayCard(0))
        assert powered.energy == 4 - cost
        assert powered.power_stacks[POWER.key] == 1
        assert powered.active_powers == [card.key]
        defended = step(powered, PlayCard(1))
        assert defended.block == 2
        struck = step(defended, PlayCard(0))
        assert struck.enemy_hp == 18


def test_apotheosis_bonuses_apply_to_upgraded_starter_cards():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, max_energy=4)
    state.hand = [APOTHEOSIS.key, STRIKE_RED.upgrade.key,
                  DEFEND_RED.upgrade.key]
    powered = step(state, PlayCard(0))
    defended = step(powered, PlayCard(1))
    struck = step(defended, PlayCard(0))
    assert defended.block == 3
    assert struck.enemy_hp == 17


def test_apotheosis_encoder_exposes_starter_damage_and_block():
    tokens = mechanic_tokens(APOTHEOSIS)
    assert any(token.effect_type == EffectType.APPLY_POWER
               and token.target == Target.SELF for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_CARD_DAMAGE_BONUS
               for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_CARD_BLOCK_BONUS
               for token in tokens)
    assert any(token.kind == 7 for token in tokens)
