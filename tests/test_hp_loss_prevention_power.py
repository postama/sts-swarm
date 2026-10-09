import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           PowerDefinition, Resource, Target, new_game, step)
from spire_rl.game.engine import _resolve


POWER = PowerDefinition("prevention", (), prevent_hp_loss=True,
                        exhaust_source_on_depletion=True)
ONE = CardDefinition("one-charge", 0,
                     (Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER),),
                     power=True)
TWO = CardDefinition("two-charges", 0,
                     (Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=POWER),),
                     power=True)


def test_prevention_consumes_only_when_hp_would_be_lost_and_exhausts_each_source():
    state = new_game(deck=(), cards={ONE.key: ONE, TWO.key: TWO}, enemy_attack=0)
    state.hand = [ONE.key, TWO.key]
    powered = step(step(state, PlayCard(0)), PlayCard(0))
    assert powered.power_stacks[POWER.key] == 3
    assert powered.active_powers == [ONE.key, TWO.key]
    powered.block = 1
    _resolve(powered, Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER))
    assert (powered.block, powered.power_stacks[POWER.key]) == (0, 3)

    _resolve(powered, Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER))
    assert powered.player_hp == 30
    assert powered.power_stacks[POWER.key] == 2
    assert powered.active_powers == [TWO.key]
    assert powered.exhaust_pile == [ONE.key]
    assert not powered.player_lost_hp_this_combat

    _resolve(powered, Effect(EffectType.LOSE_HP, 3, Target.SELF))
    assert powered.power_stacks[POWER.key] == 1
    assert powered.active_powers == [TWO.key]
    _resolve(powered, Effect(EffectType.LOSE_HP, 1, Target.SELF))
    assert POWER.key not in powered.power_stacks
    assert powered.active_powers == []
    assert powered.exhaust_pile == [ONE.key, TWO.key]
    _resolve(powered, Effect(EffectType.LOSE_HP, 1, Target.SELF))
    assert (powered.player_hp, powered.player_lost_hp_this_combat) == (29, True)


def test_hp_loss_cap_and_prevention_do_not_spend_each_other():
    state = new_game(deck=(), cards={ONE.key: ONE}, enemy_attack=0)
    state.hand = [ONE.key]
    powered = step(state, PlayCard(0))
    powered.player_hp_loss_cap_remaining = 0
    _resolve(powered, Effect(EffectType.LOSE_HP, 2, Target.SELF))
    assert powered.power_stacks[POWER.key] == 1
    powered.player_hp_loss_cap_remaining = 1
    _resolve(powered, Effect(EffectType.LOSE_HP, 2, Target.SELF))
    assert POWER.key not in powered.power_stacks
    assert powered.player_hp_loss_cap_remaining == 1
    assert powered.player_hp == 30


def test_prevention_and_source_exhaustion_are_typed_model_inputs():
    tokens = mechanic_tokens(POWER)
    assert any(token.kind == 43 and token.resource == Resource.PLAYER_HP
               for token in tokens)
    assert any(token.kind == 44 and token.resource == Resource.EXHAUST_PILE_CARDS
               for token in tokens)
    assert SemanticEntityEncoder()(POWER).shape == (64,)
    with pytest.raises(ValueError, match="source-card exhaustion"):
        PowerDefinition("bad", (), exhaust_source_on_depletion=True)
