import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, PlayCard,
                           Resource, Target, new_game, step)


FLECHETTES = CardDefinition("skill-hits-test", 1, (
    Effect(EffectType.DEAL_DAMAGE_PER_SKILL_IN_HAND, 1, Target.ENEMY,
           snapshot_before_effects=True),
), card_kind=CardKind.ATTACK)
EXTRA = CardDefinition("skill-hits-extra-test", 1, (
    Effect(EffectType.DEAL_DAMAGE_PER_SKILL_IN_HAND, 1, Target.ENEMY,
           extra_skill_hits=1, snapshot_before_effects=True),
), card_kind=CardKind.ATTACK)
SKILL = CardDefinition("skill-in-hand", 0, (), card_kind=CardKind.SKILL)
ATTACK = CardDefinition("attack-in-hand", 0, (), card_kind=CardKind.ATTACK)
CARDS = {card.key: card for card in (FLECHETTES, EXTRA, SKILL, ATTACK)}


@pytest.mark.parametrize("card,skills,damage", (
    (FLECHETTES, 0, 0), (FLECHETTES, 2, 2),
    (EXTRA, 0, 1), (EXTRA, 2, 3),
))
def test_skill_count_controls_number_of_hits(card, skills, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [card.key] + [SKILL.key] * skills + [ATTACK.key]
    after = step(state, PlayCard(0))
    assert after.enemy_hp == 10 - damage


def test_each_skill_scaled_hit_uses_block_strength_and_vulnerable():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [FLECHETTES.key, SKILL.key, SKILL.key]
    state.player_strength = 1
    state.enemy_block = 1
    state.enemy_vulnerable = 1
    after = step(state, PlayCard(0))
    assert (after.enemy_hp, after.enemy_block, after.enemy_vulnerable) == (3, 0, 0)


def test_skill_hit_count_and_bonus_are_semantic_inputs():
    token = next(token for token in mechanic_tokens(EXTRA)
                 if token.effect_type == EffectType.DEAL_DAMAGE_PER_SKILL_IN_HAND)
    assert (token.resource, token.card_kind, token.extra_skill_hits) == (
        Resource.HAND_SKILL_CARDS, CardKind.SKILL, pytest.approx(0.69314718056))
    assert SemanticEntityEncoder(embedding_dim=16, heads=2, layers=1)(EXTRA).shape == (16,)
    with pytest.raises(ValueError, match="extra Skill hits"):
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY, extra_skill_hits=1)
    with pytest.raises(ValueError, match="Skill-scaled damage"):
        Effect(EffectType.DEAL_DAMAGE_PER_SKILL_IN_HAND, 1, Target.SELF)
