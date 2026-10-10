import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           PowerDefinition, Resource, Target, Trigger,
                           TriggeredEffect, new_game, step)


POWER = PowerDefinition("block-response", (), triggered_effects=(
    TriggeredEffect(Trigger.PLAYER_BLOCK_GAINED, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
    ), max_player_block_exclusive=20),
))
GRANT = CardDefinition("grant-response", 0, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER),
), power=True)
SMALL = CardDefinition("small-block", 0, (
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
))
LARGE = CardDefinition("large-block", 0, (
    Effect(EffectType.GAIN_BLOCK, 20, Target.SELF),
))
CONDITIONAL = CardDefinition("conditional-block", 0, (
    Effect(EffectType.GAIN_BLOCK_IF_NO_BLOCK, 2, Target.SELF),
))
ENEMY_BLOCK = CardDefinition("enemy-block", 0, (
    Effect(EffectType.GAIN_BLOCK, 2, Target.ENEMY),
))
ZERO = CardDefinition("zero-block", 0, (
    Effect(EffectType.GAIN_BLOCK, 0, Target.SELF),
))
CARDS = {card.key: card for card in
         (GRANT, SMALL, LARGE, ZERO, CONDITIONAL, ENEMY_BLOCK)}


def test_block_gain_event_fires_per_positive_gain_and_checks_resulting_block():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [GRANT.key, SMALL.key, SMALL.key, ZERO.key, LARGE.key]
    for hp in (20, 19, 18, 18, 18):
        state = step(state, PlayCard(0))
        assert state.enemy_hp == hp
    assert state.block == 22


def test_alternate_player_block_gain_fires_but_enemy_block_does_not():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [GRANT.key, CONDITIONAL.key, ENEMY_BLOCK.key]
    state = step(step(state, PlayCard(0)), PlayCard(0))
    assert (state.block, state.enemy_hp) == (2, 19)
    state = step(state, PlayCard(0))
    assert (state.enemy_block, state.enemy_hp) == (2, 19)


def test_block_gain_threshold_is_typed_and_encoded():
    tokens = mechanic_tokens(POWER)
    assert any(t.trigger == Trigger.PLAYER_BLOCK_GAINED for t in tokens)
    assert any(t.resource == Resource.PLAYER_BLOCK and t.amount > 0
               for t in tokens)
    with pytest.raises(ValueError, match="Block limit"):
        TriggeredEffect(Trigger.TURN_START, 1.0, (), max_player_block_exclusive=20)
