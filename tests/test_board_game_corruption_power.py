from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, PlayCard,
                           Resource, Target, Trigger, legal_actions, new_game, step)
from spire_rl.game.content.board_game.powers import CORRUPTION, POWERS


GRANT = CardDefinition("grant-corruption", 0, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=CORRUPTION),
), power=True)
SKILL = CardDefinition("skill-under-corruption", 2, (
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
))
ATTACK = CardDefinition("attack-under-corruption", 2, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
), card_kind=CardKind.ATTACK)
CARDS = {card.key: card for card in (GRANT, SKILL, ATTACK)}


def test_corruption_power_makes_skills_free_and_exhausts_them():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [GRANT.key, SKILL.key]
    state.energy = 0
    state = step(state, PlayCard(0))
    assert PlayCard(0) in legal_actions(state)
    state = step(state, PlayCard(0))
    assert (state.energy, state.block, state.exhaust_pile) == (0, 2, [SKILL.key])


def test_corruption_power_is_registered_and_semantically_encoded():
    assert POWERS[CORRUPTION.key] is CORRUPTION
    assert CORRUPTION.max_stacks == 1
    tokens = mechanic_tokens(CORRUPTION)
    assert any(t.resource == Resource.ENERGY and t.card_kind for t in tokens)
    assert any(t.trigger == Trigger.SKILL_CARD_PLAYED and
               t.resource == Resource.EXHAUST_PILE_CARDS for t in tokens)


def test_corruption_keeps_attack_energy_cost():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [GRANT.key, SKILL.key, ATTACK.key]
    state.energy = 0
    powered = step(state, PlayCard(0))
    assert PlayCard(0) in legal_actions(powered)
    assert PlayCard(1) not in legal_actions(powered)
