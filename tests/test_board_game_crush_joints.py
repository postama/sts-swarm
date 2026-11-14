import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EnemyDefinition, PlayCard, Resource,
                           Stance, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, CRUSH_JOINTS, STRIKE_WATCHER


@pytest.mark.parametrize(("card", "stance", "expected_hp", "expected_vulnerable"), (
    (CRUSH_JOINTS, Stance.NEUTRAL, 9, 0),
    (CRUSH_JOINTS, Stance.WRATH, 8, 1),
    (CRUSH_JOINTS.upgraded(), Stance.NEUTRAL, 8, 0),
    (CRUSH_JOINTS.upgraded(), Stance.WRATH, 7, 1),
))
def test_crush_joints_applies_vulnerable_only_in_wrath(card, stance,
                                                        expected_hp, expected_vulnerable):
    state = new_game(deck=(card.key,), cards=CARDS,
                     enemy_hp=10, enemy_attack=0, hand_size=1)
    state.stance = stance
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.enemy_vulnerable) == (
        expected_hp, expected_vulnerable)


def test_crush_joints_vulnerable_applies_after_its_own_damage():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.stance = Stance.WRATH
    state.hand = [CRUSH_JOINTS.key, STRIKE_WATCHER.key]
    crushed = step(state, PlayCard(0))
    assert (crushed.enemy_hp, crushed.enemy_vulnerable) == (8, 1)
    struck = step(crushed, PlayCard(0))
    assert (struck.enemy_hp, struck.enemy_vulnerable) == (4, 0)


def test_crush_joints_variants_encode_wrath_condition():
    assert CARDS[CRUSH_JOINTS.key] is CRUSH_JOINTS
    assert CARDS[CRUSH_JOINTS.upgraded().key] is CRUSH_JOINTS.upgraded()
    for card in (CRUSH_JOINTS, CRUSH_JOINTS.upgraded()):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_VULNERABLE for token in tokens)
        assert any(token.kind == 72 and token.resource == Resource.PLAYER_STANCE
                   and token.stance == Stance.WRATH for token in tokens)


def test_crush_joints_applies_vulnerable_to_its_damaged_enemy_only():
    state = new_game(deck=(), cards=CARDS, enemies=(
        EnemyDefinition("first", 10, 0), EnemyDefinition("second", 10, 0)))
    state.stance = Stance.WRATH
    state.hand = [CRUSH_JOINTS.key]

    played = step(state, PlayCard(0, enemy_index=1))

    assert [(enemy.hp, enemy.vulnerable) for enemy in played.enemy_members] == [
        (10, 0), (8, 1)]
