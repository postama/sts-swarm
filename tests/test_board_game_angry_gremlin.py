"""Pinned sources: BGGremlinAngry.java, BGSpawnTwoGremlinsAction.java, BGExordium.java."""

import math

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, EndTurn, PlayCard,
                           Resource, Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.enemies import ANGRY_GREMLIN_VARIANTS, ENEMIES
from spire_rl.game.content.board_game.enemies.angry_gremlin import ANGRY, LEADER, MINION


STRIKE = CardDefinition("angry_gremlin_strike", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
))


def test_angry_gremlin_source_stats_and_team_are_registered():
    assert {enemy.key for enemy in ANGRY_GREMLIN_VARIANTS} <= ENEMIES.keys()
    assert [(enemy.hp, enemy.attack) for enemy in ANGRY_GREMLIN_VARIANTS] == [
        (4, 1), (4, 1),
    ]
    assert LEADER.prebattle_effects[0].amount == 2
    assert len(LEADER.prebattle_effects[0].enemy_options) == 8
    assert {option.key for option in LEADER.prebattle_effects[0].enemy_options} == {
        "BGGremlinAngry", "BGGremlinSneaky", "BGGremlinFat", "BGGremlinWizard",
    }


def test_angry_power_gains_strength_after_attack_hp_loss():
    state = new_game(deck=(), cards={STRIKE.key: STRIKE}, enemy=MINION,
                     player_hp=20)
    assert state.enemy_power_stacks[ANGRY.key] == 1
    state.hand = [STRIKE.key]
    hurt = step(state, PlayCard(0))
    assert (hurt.enemy_hp, hurt.enemy_strength, hurt.enemy_attack) == (3, 1, 1)
    after = step(hurt, EndTurn())
    assert after.player_hp == 18
    blocked = new_game(deck=(), cards={STRIKE.key: STRIKE}, enemy=MINION)
    blocked.enemy_block = 1
    blocked.hand = [STRIKE.key]
    result = step(blocked, PlayCard(0))
    assert (result.enemy_hp, result.enemy_strength) == (4, 0)


def test_angry_power_requires_attack_hp_loss_and_preserves_future_damage():
    skill = CardDefinition("angry_gremlin_damage_skill", 0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
    ), card_kind=CardKind.SKILL)
    state = new_game(deck=(), cards={skill.key: skill, STRIKE.key: STRIKE},
                     enemy=MINION)
    state.hand = [skill.key, STRIKE.key]
    after_skill = step(state, PlayCard(0))
    assert (after_skill.enemy_hp, after_skill.enemy_strength) == (3, 0)
    after_attack = step(after_skill, PlayCard(0))
    assert (after_attack.enemy_hp, after_attack.enemy_strength) == (2, 1)
    assert step(after_attack, EndTurn()).player_hp == 28


def test_leader_starts_with_two_weighted_pool_gremlins():
    state = new_game(seed=2, deck=(), enemy=LEADER)
    assert len(state.enemy_members) == 3
    assert state.enemy_power_stacks[ANGRY.key] == 1
    assert all(member.summoner_index == 0 for member in state.enemy_members[1:])
    assert len(state.summon_pools["gremlin_team"]) == 6
    assert all(member.definition.key in {
        "BGGremlinAngry", "BGGremlinSneaky", "BGGremlinFat", "BGGremlinWizard"}
        for member in state.enemy_members[1:])


def test_angry_gremlin_model_input_includes_damage_reaction_and_pool():
    tokens = mechanic_tokens(LEADER)
    assert any(token.effect_type == EffectType.SUMMON_ENEMY
               and token.amount == math.log1p(2) for token in tokens)
    assert any(token.trigger == Trigger.ENEMY_ATTACK_HP_LOST for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_STRENGTH
               and token.resource == Resource.ENEMY_STRENGTH
               and token.amount == math.log1p(1) for token in tokens)
    assert SemanticEntityEncoder()(LEADER).shape == (64,)
