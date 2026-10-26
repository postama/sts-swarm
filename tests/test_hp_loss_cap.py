import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, EnemyDefinition,
                           PlayCard, PotionDefinition, PowerDefinition, Resource,
                           Target, Trigger, TriggeredEffect,
                           UsePotion, new_game, step)
from spire_rl.game.definitions import ScriptedEnemyMove


POWER = PowerDefinition("test-hp-loss-cap", (
    Effect(EffectType.SET_HP_LOSS_CAP, 1, Target.SELF),
), (TriggeredEffect(Trigger.TURN_START, 1.0, (
    Effect(EffectType.CLEAR_HP_LOSS_CAP, 0, Target.SELF),
)),), max_stacks=1)
POTION = PotionDefinition("test-hp-loss-cap-potion", (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER),
))
EMPTY = CardDefinition("hp-cap-filler", 0, ())


def test_block_absorbs_damage_before_shared_hp_loss_cap_and_turn_start_removes_it():
    state = new_game(deck=(EMPTY.key,), cards={EMPTY.key: EMPTY},
                     potions=(POTION,), hand_size=1, enemy_attack=4)
    state.player_hp = 10
    state.block = 2
    protected = step(state, UsePotion(0))
    assert protected.player_hp_loss_cap_remaining == 1
    assert protected.power_stacks[POWER.key] == 1
    result = step(protected, EndTurn())
    assert result.player_hp == 9
    assert result.player_hp_loss_cap_remaining is None
    assert POWER.key not in result.power_stacks


def test_cap_limits_multiple_hits_to_one_total_hp_loss():
    enemy = EnemyDefinition("double-hit", 20, 0, scripted_moves=(
        ScriptedEnemyMove("two hits", (
            Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
            Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
        )),
    ))
    state = new_game(deck=(EMPTY.key,), cards={EMPTY.key: EMPTY},
                     potions=(POTION,), enemy=enemy, hand_size=1)
    state.player_hp = 10
    result = step(step(state, UsePotion(0)), EndTurn())
    assert result.player_hp == 9


def test_cap_also_limits_direct_hp_loss_and_cannot_replenish_while_active():
    loss = CardDefinition("hp-loss-card", 0, (
        Effect(EffectType.LOSE_HP, 3, Target.SELF),
    ))
    cards = {loss.key: loss}
    state = new_game(deck=(loss.key,), cards=cards,
                     potions=(POTION, POTION), hand_size=1)
    state.hand = [loss.key]
    state.player_hp = 10
    protected = step(state, UsePotion(0))
    after_loss = step(protected, PlayCard(0))
    assert after_loss.player_hp == 9
    assert after_loss.player_hp_loss_cap_remaining == 0
    second_potion = step(after_loss, UsePotion(0))
    assert second_potion.player_hp_loss_cap_remaining == 0
    assert second_potion.power_stacks[POWER.key] == 1


def test_cap_counts_hp_lost_earlier_in_turn_even_after_healing():
    loss = CardDefinition("early-loss", 0, (
        Effect(EffectType.LOSE_HP, 2, Target.SELF),))
    heal = CardDefinition("heal", 0, (
        Effect(EffectType.HEAL, 2, Target.SELF),))
    state = new_game(deck=(), cards={card.key: card for card in (loss, heal)},
                     potions=(POTION,), enemy_attack=3)
    state.player_hp = 10
    state.hand = [loss.key, heal.key]

    damaged = step(state, PlayCard(0))
    assert damaged.player_hp_lost_this_turn == 2
    healed = step(damaged, PlayCard(0))
    assert healed.player_hp == 10
    assert healed.player_hp_lost_this_turn == 2

    protected = step(healed, UsePotion(0))
    assert protected.player_hp_loss_cap_remaining == 0
    next_turn = step(protected, EndTurn())
    assert next_turn.player_hp == 10
    assert next_turn.player_hp_lost_this_turn == 0


def test_hp_loss_cap_power_has_typed_model_inputs():
    tokens = mechanic_tokens(POWER)
    assert any(t.effect_type == EffectType.SET_HP_LOSS_CAP
               and t.resource == Resource.PLAYER_HP for t in tokens)
    assert any(t.effect_type == EffectType.CLEAR_HP_LOSS_CAP
               and t.resource == Resource.PLAYER_HP for t in tokens)
    assert any(t.kind == 303 and t.resource == Resource.PLAYER_HP_LOST_THIS_TURN
               for t in tokens)
    assert any(t.kind == 29 and t.amount > 0 for t in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, heads=2, layers=1)(POWER).shape == (16,)
    with pytest.raises(ValueError, match="maximum power stacks"):
        PowerDefinition("invalid", POWER.stack_effects, max_stacks=0)
