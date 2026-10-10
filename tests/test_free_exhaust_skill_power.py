from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType,
                           PlayCard, PowerDefinition, ReplayCard, Resource, Target, Trigger,
                           legal_actions, new_game, step)


POWER = PowerDefinition("test-free-exhaust-skills", (), max_stacks=1,
                        free_skills=True, exhaust_skills_on_play=True)
GRANT = CardDefinition("grant-free-skills", 0, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER),
), power=True)
SKILL = CardDefinition("expensive-skill", 2, (
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
), card_kind=CardKind.SKILL)
ATTACK = CardDefinition("expensive-attack", 2, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
), card_kind=CardKind.ATTACK)
REMOVE = CardDefinition("remove-free-skills", 0, (
    Effect(EffectType.REMOVE_POWER, 0, Target.SELF, power=POWER),
))
CARDS = {card.key: card for card in (GRANT, SKILL, ATTACK, REMOVE)}


def test_power_makes_skills_legal_at_zero_energy_then_exhausts_them():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [GRANT.key, SKILL.key, ATTACK.key]
    state.energy = 0
    assert PlayCard(1) not in legal_actions(state)
    state = step(state, PlayCard(0))
    assert PlayCard(0) in legal_actions(state)
    assert PlayCard(1) not in legal_actions(state)
    state = step(state, PlayCard(0))
    assert (state.energy, state.block, state.exhaust_pile) == (0, 2, [SKILL.key])
    assert SKILL.key not in state.discard_pile


def test_free_and_exhaust_rules_stop_when_power_is_removed():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [GRANT.key, REMOVE.key, SKILL.key]
    state = step(step(state, PlayCard(0)), PlayCard(0))
    state.energy = 2
    state = step(state, PlayCard(0))
    assert (state.energy, state.exhaust_pile, state.discard_pile[-1]) == (
        0, [REMOVE.key], SKILL.key)


def test_skill_marked_for_exhaust_stays_marked_through_replay():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [GRANT.key, REMOVE.key]
    state = step(state, PlayCard(0))
    state.skill_replays = 1
    state = step(state, PlayCard(0))
    assert state.pending_skill_replay == REMOVE.key
    assert POWER.key not in state.power_stacks
    state = step(state, ReplayCard())
    assert REMOVE.key in state.exhaust_pile


def test_skill_power_rules_are_semantic_tokens():
    tokens = mechanic_tokens(POWER)
    assert any(t.card_kind == CardKind.SKILL and t.resource == Resource.ENERGY
               for t in tokens)
    assert any(t.card_kind == CardKind.SKILL and
               t.resource == Resource.EXHAUST_PILE_CARDS and
               t.trigger == Trigger.SKILL_CARD_PLAYED for t in tokens)
