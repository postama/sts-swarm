import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, EffectType, EndTurn, PlayCard, Target, Trigger,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, SWIVEL, TWIN_STRIKE
from spire_rl.game.content.board_game.powers import FREE_ATTACK
from spire_rl.game.content.board_game.relics import WRIST_BLADE


@pytest.mark.parametrize("card,block,target", (
    (SWIVEL, 2, Target.SELF),
    (SWIVEL.upgrade, 3, Target.ANY_PLAYER),
))
def test_swivel_grants_block_and_makes_next_attack_free(card, block, target):
    state = new_game(deck=(), cards=CARDS, relics=(WRIST_BLADE,),
                     enemy_hp=20, enemy_attack=0)
    state.hand = [card.key, TWIN_STRIKE.key]
    state.player_dexterity = 1
    powered = step(state, PlayCard(0))
    assert powered.block == block + 1
    assert powered.energy == state.energy - 2
    assert powered.power_stacks[FREE_ATTACK.key] == 1
    powered.energy = 0
    assert PlayCard(0) in legal_actions(powered)
    attacked = step(powered, PlayCard(0))
    assert attacked.enemy_hp == 16
    assert attacked.energy == 0
    assert FREE_ATTACK.key not in attacked.power_stacks
    assert any(token.effect_type == EffectType.GAIN_BLOCK and token.target == target
               and token.amount == math.log1p(block)
               for token in mechanic_tokens(card))


def test_swivel_registered_and_encodes_free_attack_power():
    assert CARDS[SWIVEL.key] is SWIVEL
    assert CARDS[SWIVEL.upgrade.key] is SWIVEL.upgrade
    for card in (SWIVEL, SWIVEL.upgrade):
        assert card.kind == CardKind.SKILL
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_POWER for token in tokens)
        assert any(token.effect_type == EffectType.GRANT_NEXT_ATTACK_FREE for token in tokens)


def test_swivel_free_attack_power_expires_if_unused_at_turn_end():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [SWIVEL.key]

    powered = step(state, PlayCard(0))
    next_turn = step(powered, EndTurn())

    assert FREE_ATTACK.key not in next_turn.power_stacks
    next_turn.hand = [TWIN_STRIKE.key]
    next_turn.energy = 0
    assert PlayCard(0) not in legal_actions(next_turn)
    tokens = mechanic_tokens(FREE_ATTACK)
    assert any(token.effect_type == EffectType.GRANT_NEXT_ATTACK_FREE
               for token in tokens)
    assert any(token.trigger == Trigger.END_TURN for token in tokens)
