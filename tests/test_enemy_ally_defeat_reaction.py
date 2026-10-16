"""Survivors can gain a persistent move after a specified ally falls."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           EnemyDefinition, PlayCard, Resource, Target, Trigger,
                           new_game, step)
from spire_rl.game.definitions import ScriptedEnemyMove


STRIKE = CardDefinition("ally_defeat_strike", 1, (
    Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),
))
FURY = ScriptedEnemyMove("fury", (
    Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),
))
SURVIVOR = EnemyDefinition("survivor", 8, 0,
                           on_ally_defeat_keys=("partner",),
                           on_ally_defeat_effects=(Effect(
                               EffectType.GAIN_STRENGTH, 1, Target.ENEMY),),
                           on_ally_defeat_move=FURY)


def test_named_ally_death_immediately_changes_survivor_intent_and_future_turns():
    state = new_game(deck=(), cards={STRIKE.key: STRIKE},
                     enemies=(SURVIVOR, EnemyDefinition("partner", 3, 0)),
                     player_hp=20)
    state.hand = [STRIKE.key]
    changed = step(state, PlayCard(0, enemy_index=1))
    assert (changed.enemy_strength, changed.enemy_attack,
            changed.enemy_ally_defeat_move_active) == (1, 4, True)
    assert state.enemy_strength == 0
    after = step(changed, EndTurn())
    assert after.player_hp == 16
    assert after.enemy_attack == 4
    assert step(after, EndTurn()).player_hp == 12


def test_other_ally_death_does_not_activate_reaction():
    state = new_game(deck=(), cards={STRIKE.key: STRIKE},
                     enemies=(SURVIVOR, EnemyDefinition("unrelated", 3, 0)))
    state.hand = [STRIKE.key]
    result = step(state, PlayCard(0, enemy_index=1))
    assert not result.enemy_ally_defeat_move_active
    assert result.enemy_strength == 0


def test_ally_reaction_is_structured_for_encoder():
    tokens = mechanic_tokens(SURVIVOR)
    assert any(token.kind == 165 and token.trigger == Trigger.ALLY_DEFEATED
               and token.resource == Resource.LIVING_ENEMIES for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_STRENGTH
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.kind == 166 and token.trigger == Trigger.ENEMY_TURN
               for token in tokens)
    assert SemanticEntityEncoder()(SURVIVOR).shape == (64,)
    with pytest.raises(ValueError, match="ally-defeat reaction"):
        EnemyDefinition("invalid", 4, 0, on_ally_defeat_move=FURY)
