import pytest
from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EnemyDefinition, PlayCard, Resource,
                           Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, FLECHETTES


@pytest.mark.parametrize("key,skills,damage", (
    ("BGFlechettes", 0, 0),
    ("BGFlechettes", 2, 2),
    ("BGFlechettes+", 0, 1),
    ("BGFlechettes+", 2, 3),
))
def test_flechettes_hits_for_skills_left_in_hand_plus_upgrade(key, skills, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [key] + ["BGDefend_G"] * skills + ["BGStrike_G"]
    after = step(state, PlayCard(0))
    assert after.enemy_hp == 10 - damage


def test_flechettes_hits_resolve_separately_through_block():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [FLECHETTES.key, "BGDefend_G", "BGDefend_G"]
    state.enemy_block = 1
    after = step(state, PlayCard(0))
    assert (after.enemy_hp, after.enemy_block) == (9, 0)


def test_flechettes_is_registered_and_encodes_skill_count_and_bonus():
    assert CARDS[FLECHETTES.key] is FLECHETTES
    assert CARDS[FLECHETTES.upgrade.key] is FLECHETTES.upgrade
    for card, extra in ((FLECHETTES, 0), (FLECHETTES.upgrade, 1)):
        token = next(token for token in mechanic_tokens(card)
                     if token.effect_type == EffectType.DEAL_DAMAGE_PER_SKILL_IN_HAND)
        assert token.resource == Resource.HAND_SKILL_CARDS
        assert token.snapshot_before_effects
        assert card.effects[0].extra_skill_hits == extra


def test_flechettes_repeats_strength_scaled_hits_on_chosen_enemy():
    for card, hits in ((FLECHETTES, 2), (FLECHETTES.upgrade, 3)):
        state = new_game(deck=(), cards=CARDS, enemies=(
            EnemyDefinition("first", 10, 0), EnemyDefinition("second", 10, 0)))
        state.hand = [card.key, "BGDefend_G", "BGDefend_G", "BGStrike_G"]
        state.player_strength = 1
        state.enemy_members[1].block = 1
        result = step(state, PlayCard(0, enemy_index=1))
        assert [enemy.hp for enemy in result.enemy_members] == [10, 11 - 2 * hits]
        assert result.enemy_members[1].block == 0

        token = next(t for t in mechanic_tokens(card) if t.kind == 5)
        assert token.target == Target.ENEMY
        assert token.resource == Resource.HAND_SKILL_CARDS
        assert token.amount == log1p(1)
        assert token.extra_skill_hits == log1p(hits - 2)
