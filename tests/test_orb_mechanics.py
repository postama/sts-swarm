import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, OrbDefinition,
                           PlayCard, RelicDefinition, Target, Trigger, TriggeredEffect,
                           new_game, step)


LIGHT = OrbDefinition(
    "test_light", (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),),
    (Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),),
)
FROST = OrbDefinition(
    "test_frost", (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),),
    (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),),
)


def _channel(orb):
    return CardDefinition("channel", 0, (Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=orb),))


def test_channel_order_passive_and_overflow_evoke_share_damage_and_block_rules():
    card = _channel(LIGHT)
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1,
                     orb_slots=1, enemy_hp=10, enemy_attack=0)
    state.enemy_block = 1
    state.player_strength = 5
    state.enemy_vulnerable = 2
    first = step(state, PlayCard(0))
    assert first.orbs == [LIGHT]
    assert state.orbs == []
    after_turn = step(first, EndTurn())
    assert (after_turn.enemy_block, after_turn.enemy_hp) == (0, 10)
    overflowing = step(after_turn, PlayCard(0))
    assert (overflowing.enemy_hp, overflowing.orbs) == (8, [LIGHT])
    assert first.orbs == [LIGHT]


def test_orb_block_uses_same_block_resource_without_card_dexterity():
    card = _channel(FROST)
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1,
                     orb_slots=1, enemy_attack=2)
    state.player_dexterity = 3
    after_channel = step(state, PlayCard(0))
    after_turn = step(after_channel, EndTurn())
    assert after_turn.player_hp == state.player_hp - 1
    assert after_turn.orbs == [FROST]


def test_prebattle_channel_and_zero_slots():
    relic = RelicDefinition("orb_relic", (TriggeredEffect(
        Trigger.PRE_BATTLE, 1.0, (Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=LIGHT),)),))
    state = new_game(deck=("strike",), hand_size=1, relics=(relic,))
    assert state.orbs == [LIGHT]
    empty = new_game(deck=("strike",), hand_size=1, relics=(relic,), orb_slots=0)
    assert empty.orbs == []


def test_orb_mechanics_and_nested_channel_are_encoded():
    assert mechanic_tokens(LIGHT) != mechanic_tokens(FROST)
    assert any(t.trigger == Trigger.ORB_PASSIVE for t in mechanic_tokens(LIGHT))
    assert any(t.trigger == Trigger.ORB_EVOKE for t in mechanic_tokens(LIGHT))
    assert mechanic_tokens(_channel(LIGHT)) != mechanic_tokens(_channel(FROST))
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)([_channel(LIGHT), LIGHT]).shape == (2, 16)


def test_invalid_channel_definitions():
    with pytest.raises(ValueError):
        Effect(EffectType.CHANNEL_ORB, 1, Target.SELF)
    with pytest.raises(ValueError):
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF, orb=FROST)
