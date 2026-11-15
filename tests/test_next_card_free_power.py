import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard, ReplayCard,
                           PowerDefinition, Resource, Target, Trigger,
                           legal_actions, new_game, step)


POWER = PowerDefinition("next-card-free", (
    Effect(EffectType.GRANT_NEXT_CARD_FREE, 1, Target.SELF),
), max_stacks=1, expires_after_end_turn=True)
GRANT = CardDefinition("grant-free-card", 0, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER),
))
EXPENSIVE = CardDefinition("expensive-attack", 2, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
))
X_COST = CardDefinition("x-attack", -1, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
))
CARDS = {card.key: card for card in (GRANT, EXPENSIVE, X_COST)}


def test_purged_skill_replay_does_not_consume_next_card_waiver():
    copied_skill = CardDefinition("copied-skill", 1, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),))
    state = new_game(deck=(), cards={copied_skill.key: copied_skill},
                     enemy_attack=0)
    state.player_power_definitions[POWER.key] = POWER
    state.power_stacks[POWER.key] = 1
    state.pending_skill_replay = copied_skill.key
    replayed = step(state, ReplayCard())
    assert (replayed.block, replayed.power_stacks[POWER.key]) == (1, 1)


def test_next_card_is_legal_and_free_at_zero_energy_then_waiver_is_consumed():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [GRANT.key]
    powered = step(state, PlayCard(0))
    powered.energy = 0
    powered.hand = [EXPENSIVE.key, EXPENSIVE.key]
    assert PlayCard(0) in legal_actions(powered)
    after = step(powered, PlayCard(0))
    assert after.enemy_hp == 8
    assert after.energy == 0
    assert POWER.key not in after.power_stacks
    assert PlayCard(0) not in legal_actions(after)
    assert powered.power_stacks[POWER.key] == 1


def test_unused_cost_waiver_expires_at_end_of_turn():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [GRANT.key]
    powered = step(state, PlayCard(0))
    assert POWER.key in powered.power_stacks
    after = step(powered, EndTurn())
    assert POWER.key not in after.power_stacks


def test_next_card_free_power_uses_zero_x_energy():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [GRANT.key]
    powered = step(state, PlayCard(0))
    powered.hand = [X_COST.key]
    assert PlayCard(0, x_energy=0) in legal_actions(powered)
    after = step(powered, PlayCard(0, x_energy=0))
    assert after.energy == powered.energy
    assert POWER.key not in after.power_stacks


def test_cost_waiver_is_typed_and_expires_in_encoder():
    tokens = mechanic_tokens(POWER)
    assert any(token.effect_type == EffectType.GRANT_NEXT_CARD_FREE
               and token.resource == Resource.CARD_COST for token in tokens)
    assert any(token.trigger == Trigger.END_TURN for token in tokens)
    with pytest.raises(ValueError, match="next-card cost waiver"):
        Effect(EffectType.GRANT_NEXT_CARD_FREE, 2, Target.SELF)
