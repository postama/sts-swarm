import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Stance, Trigger, new_game, step
from spire_rl.game.content.board_game.cards import (CARDS, CRESCENDO,
                                                     EMPTY_FIST, MENTAL_FORTRESS)
from spire_rl.game.content.board_game.cards.mental_fortress import POWER


@pytest.mark.parametrize(("card", "per_change"), (
    (MENTAL_FORTRESS, 1), (MENTAL_FORTRESS.upgraded(), 2),
))
def test_mental_fortress_grants_block_only_for_real_stance_changes(card, per_change):
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [card.key, CRESCENDO.key, CRESCENDO.key, EMPTY_FIST.key]
    state.player_dexterity = 1
    powered = step(state, PlayCard(0))
    first = step(powered, PlayCard(0))
    repeated = step(first, PlayCard(0))
    exited = step(repeated, PlayCard(0))
    assert powered.power_stacks[POWER.key] == per_change
    assert (powered.block, first.block, repeated.block, exited.block) == (
        0, per_change, per_change, per_change * 2)
    assert (exited.stance, exited.enemy_hp, exited.energy) == (
        Stance.NEUTRAL, 7, 1)


def test_mental_fortress_variants_encode_power_trigger_and_block():
    for card, stacks in ((MENTAL_FORTRESS, 1),
                         (MENTAL_FORTRESS.upgraded(), 2)):
        assert CARDS[card.key] is card
        assert card.power
        tokens = mechanic_tokens(card)
        assert any(token.kind == 5 and token.effect_type == EffectType.APPLY_POWER
                   and token.amount == math.log1p(stacks) for token in tokens)
        assert any(token.trigger == Trigger.STANCE_CHANGED for token in tokens)
        assert any(token.kind == 5 and token.effect_type == EffectType.GAIN_BLOCK
                   for token in tokens)
