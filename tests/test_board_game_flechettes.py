import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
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
