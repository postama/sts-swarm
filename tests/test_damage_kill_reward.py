import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseEnemyTarget, ChooseScryDiscards,
                           Effect, EffectType, EnemyDefinition, OrbDefinition, PlayCard,
                           PowerDefinition, Resource, Target, Trigger, TriggeredEffect,
                           new_game, step)
from spire_rl.game.definitions import ScriptedEnemyMove


MINION = PowerDefinition("test-minion", (), is_minion=True)
ATTACK = CardDefinition("kill-strength-reward", 1, (
    Effect(EffectType.DEAL_DAMAGE, 5, Target.ENEMY),
    Effect(EffectType.GAIN_STRENGTH, 2, Target.SELF,
           requires_previous_damage_kill=True, excludes_minion=True),
))
OTHER_KILL = CardDefinition("other-kill", 1, (
    Effect(EffectType.DEFEAT_SELF, 0, Target.ENEMY),
    Effect(EffectType.DEAL_DAMAGE, 5, Target.ENEMY),
    Effect(EffectType.GAIN_STRENGTH, 2, Target.SELF,
           requires_previous_damage_kill=True, excludes_minion=True),
))


@pytest.mark.parametrize("hp,block,minion,strength", [
    (5, 0, False, 2), (6, 0, False, 0), (5, 1, False, 0),
    (5, 0, True, 0),
])
def test_strength_requires_own_damage_kill_and_non_minion(hp, block, minion, strength):
    state = new_game(deck=(), cards={ATTACK.key: ATTACK},
                     enemy_hp=hp, enemy_attack=0)
    state.hand = [ATTACK.key]
    state.enemy_block = block
    if minion:
        state.enemy_power_stacks[MINION.key] = 1
        state.enemy_power_definitions[MINION.key] = MINION
    assert step(state, PlayCard(0)).player_strength == strength


def test_reward_does_not_follow_some_other_effects_kill():
    state = new_game(deck=(), cards={OTHER_KILL.key: OTHER_KILL},
                     enemy_hp=5, enemy_attack=0)
    state.hand = [OTHER_KILL.key]
    assert step(state, PlayCard(0)).player_strength == 0


@pytest.mark.parametrize("block,strength", [(0, 2), (1, 0)])
def test_reward_checks_the_damage_resolved_after_a_choice(block, strength):
    card = CardDefinition("inspect-then-strike", 1, (
        Effect(EffectType.SCRY, 1, Target.SELF),
        *ATTACK.effects,
    ))
    state = new_game(deck=(), cards={card.key: card}, enemy_hp=5, enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = [card.key]
    state.enemy_block = block

    pending = step(state, PlayCard(0))
    assert pending.enemy_hp == 5
    resolved = step(pending, ChooseScryDiscards(()))
    assert resolved.enemy_hp == block
    assert resolved.player_strength == strength


@pytest.mark.parametrize("pause_before_hit", [False, True])
def test_kill_reward_survives_a_target_choice_triggered_by_lethal_damage(pause_before_hit):
    reaction = PowerDefinition("react-to-damage", (), (
        TriggeredEffect(Trigger.ENEMY_DAMAGE_HP_LOST, 1.0, (
            Effect(EffectType.APPLY_WEAK, 1, Target.CHOSEN_ENEMY),
        )),
    ))
    enemies = (EnemyDefinition("reacting", 5, 0, prebattle_effects=(
        Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=reaction),
    )), EnemyDefinition("survivor", 6, 0))
    pause = (Effect(EffectType.SCRY, 1, Target.SELF),) if pause_before_hit else ()
    card = CardDefinition("hit-with-reaction", 0, (*pause, *ATTACK.effects))
    state = new_game(deck=(), cards={card.key: card}, enemies=enemies)
    state.hand = [card.key]
    state.draw_pile = [card.key]

    pending = step(state, PlayCard(0))
    if pause_before_hit:
        pending = step(pending, ChooseScryDiscards(()))
    assert pending.enemy_members[0].hp == 0
    assert pending.player_strength == 0
    resolved = step(pending, ChooseEnemyTarget(1))
    assert resolved.player_strength == 2
    assert resolved.enemy_members[1].weak == 1


@pytest.mark.parametrize("hp,expected", [(5, 2), (6, 0)])
def test_reward_for_deferred_damage_including_the_final_enemy(hp, expected):
    card = CardDefinition("choose-then-strike", 1, (
        Effect(EffectType.DEAL_DAMAGE, 5, Target.CHOSEN_ENEMY),
        ATTACK.effects[1],
    ))
    state = new_game(deck=(), cards={card.key: card}, enemy_hp=hp, enemy_attack=0)
    state.hand = [card.key]

    pending = step(state, PlayCard(0))
    assert pending.enemy_hp == hp
    resolved = step(pending, ChooseEnemyTarget(0))
    assert resolved.enemy_hp == hp - 5
    assert resolved.player_strength == expected
    assert resolved.pending_card_effect_continuation is None


def test_deferred_damage_reward_checks_the_chosen_enemys_minion_status():
    card = CardDefinition("choose-then-strike", 1, (
        Effect(EffectType.DEAL_DAMAGE, 5, Target.CHOSEN_ENEMY),
        ATTACK.effects[1],
    ))
    enemies = (
        EnemyDefinition("guard", 6, 0),
        EnemyDefinition("minion", 5, 0, prebattle_effects=(
            Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=MINION),
        )),
    )
    state = new_game(deck=(), cards={card.key: card}, enemies=enemies)
    state.hand = [card.key]

    resolved = step(step(state, PlayCard(0)), ChooseEnemyTarget(1))
    assert [enemy.hp for enemy in resolved.enemy_members] == [6, 0]
    assert resolved.player_strength == 0


def test_deferred_energy_scaled_damage_uses_one_target_and_reports_the_kill():
    card = CardDefinition("choose-then-repeat", -1, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.CHOSEN_ENEMY,
               x_repeat_per_energy=1),
        ATTACK.effects[1],
    ))
    enemies = (EnemyDefinition("guard", 6, 0), EnemyDefinition("target", 3, 0))
    state = new_game(deck=(), cards={card.key: card}, enemies=enemies)
    state.hand = [card.key]
    state.enemy_members[1].block = 1

    pending = step(state, PlayCard(0, x_energy=2))
    resolved = step(pending, ChooseEnemyTarget(1))
    assert [enemy.hp for enemy in resolved.enemy_members] == [6, 0]
    assert not resolved.pending_enemy_target_effects
    assert resolved.player_strength == 2


@pytest.mark.parametrize("target", [Target.CHOSEN_ENEMY_ROW, Target.ALL_ENEMIES])
@pytest.mark.parametrize("minion,expected_strength", [(False, 2), (True, 0)])
def test_area_reward_checks_the_enemy_actually_defeated(target, minion, expected_strength):
    card = CardDefinition("row-hit-and-reward", 0, (
        Effect(EffectType.DEAL_DAMAGE, 2, target),
        ATTACK.effects[1],
    ))
    minion_effects = (Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=MINION),)
    enemies = (EnemyDefinition("survivor", 6, 0),
               EnemyDefinition("defeated", 2, 0,
                               prebattle_effects=minion_effects if minion else ()))
    state = new_game(deck=(), cards={card.key: card}, enemies=enemies, enemy_rows=(0, 0))
    state.hand = [card.key]

    resolved = step(state, PlayCard(0))
    if target == Target.CHOSEN_ENEMY_ROW:
        resolved = step(resolved, ChooseEnemyTarget(0))
    assert [enemy.hp for enemy in resolved.enemy_members] == [4, 0]
    assert resolved.player_strength == expected_strength


@pytest.mark.parametrize("repeat_with_energy", [False, True])
@pytest.mark.parametrize("block,expected_strength", [(0, 2), (1, 0)])
def test_repeated_hits_report_kills_after_block(
        repeat_with_energy, block, expected_strength):
    if repeat_with_energy:
        damage = Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY, x_repeat_per_energy=1)
    else:
        damage = Effect(EffectType.DEAL_DAMAGE_PER_RESOURCE, 2, Target.ENEMY,
                        repeat_resource=Resource.MIRACLES)
    card = CardDefinition("repeat-and-reward", -1 if repeat_with_energy else 0,
                          (damage, ATTACK.effects[1]))
    state = new_game(deck=(), cards={card.key: card}, enemy_hp=4, enemy_attack=0)
    state.hand = [card.key]
    state.miracles = 0 if repeat_with_energy else 2
    state.enemy_block = block

    resolved = step(state, PlayCard(0, x_energy=2 if repeat_with_energy else None))
    assert resolved.enemy_block == 0
    assert resolved.enemy_hp == block
    assert resolved.player_strength == expected_strength


@pytest.mark.parametrize("damage_type", [
    EffectType.DEAL_DAMAGE_PER_HAND_EXHAUSTED,
    EffectType.DEAL_DAMAGE_PER_ORB,
    EffectType.DEAL_DAMAGE_PER_SKILL_IN_HAND,
    EffectType.DEAL_DAMAGE_PER_ATTACK_PLAYED,
    EffectType.DEAL_DAMAGE_PER_ENEMY_INTENDED_HIT,
])
def test_counted_damage_reports_defeat_on_the_second_hit(damage_type):
    setup = ()
    if damage_type == EffectType.DEAL_DAMAGE_PER_HAND_EXHAUSTED:
        setup = (Effect(EffectType.EXHAUST_HAND, 0, Target.SELF),)
    card = CardDefinition("count-hits", 0, (
        *setup, Effect(damage_type, 2, Target.ENEMY), ATTACK.effects[1],
    ))
    skill = CardDefinition("held-skill", 0, (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),))
    orb = OrbDefinition("test-orb", (), ())
    enemy_hit = Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER)
    enemy = EnemyDefinition("test-enemy", 3, 0, scripted_moves=(
        ScriptedEnemyMove("two-hits", (enemy_hit, enemy_hit)),
    ))
    state = new_game(deck=(), cards={card.key: card, skill.key: skill}, enemy=enemy)
    state.hand = [card.key, skill.key, skill.key]
    state.orbs = [orb, orb]
    state.attacks_played_this_turn = 2
    state.enemy_block = 1

    resolved = step(state, PlayCard(0))
    assert resolved.enemy_hp == 0
    assert resolved.player_strength == 2


def test_damage_kill_and_minion_conditions_are_encoded():
    tokens = mechanic_tokens(ATTACK)
    assert any(t.effect_type == EffectType.GAIN_STRENGTH and
               t.resource == Resource.PLAYER_STRENGTH and t.enemy_defeat_condition
               for t in tokens)
    assert any(t.kind == 64 and t.resource == Resource.ENEMY_HP for t in tokens)
    assert any(t.kind == 65 for t in tokens)
    assert any(t.kind == 66 for t in mechanic_tokens(MINION))
    with pytest.raises(ValueError, match="damage kill reward"):
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF,
               requires_previous_damage_kill=True)


def test_lethal_phase_only_counts_as_kill_when_enemy_says_so():
    lethal_move = ScriptedEnemyMove("next-phase", (
        Effect(EffectType.DEFEAT_SELF, 0, Target.ENEMY),
    ))
    for counts_as_kill in (False, True):
        enemy = EnemyDefinition("phase-enemy", hp=5, attack=0,
                                on_lethal_move=lethal_move,
                                lethal_phase_counts_as_kill=counts_as_kill)
        state = new_game(deck=(), cards={ATTACK.key: ATTACK}, enemy=enemy)
        state.hand = [ATTACK.key]
        played = step(state, PlayCard(0))
        assert played.enemy_pending_lethal_move
        assert played.player_strength == (2 if counts_as_kill else 0)
        assert any(token.kind == 304 and token.resource == Resource.ENEMY_HP
                   for token in mechanic_tokens(enemy)) == counts_as_kill
    with pytest.raises(ValueError, match="kill-qualified lethal phase"):
        EnemyDefinition("invalid-phase", hp=5, attack=0,
                        lethal_phase_counts_as_kill=True)
