import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Trigger, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_RED
from spire_rl.game.content.board_game.relics import (BURNING_BLOOD,
                                                      MEAT_ON_THE_BONE, RELICS)


@pytest.mark.parametrize(("hp", "expected"), ((1, 4), (3, 4), (4, 4), (5, 5)))
def test_meat_on_the_bone_heals_to_four_before_victory(hp, expected):
    state = new_game(deck=(STRIKE_RED.key,), cards=CARDS,
                     relics=(MEAT_ON_THE_BONE,), enemy_hp=1,
                     player_hp=hp, player_max_hp=6, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.winner, result.player_hp) == ("player", expected)


def test_meat_on_the_bone_precedes_burning_blood_in_either_inventory_order():
    for relics in ((MEAT_ON_THE_BONE, BURNING_BLOOD),
                   (BURNING_BLOOD, MEAT_ON_THE_BONE)):
        state = new_game(deck=(STRIKE_RED.key,), cards=CARDS,
                         relics=relics, enemy_hp=1, player_hp=3,
                         player_max_hp=6, hand_size=1)
        assert step(state, PlayCard(0)).player_hp == 5


def test_meat_on_the_bone_heal_respects_maximum_hp():
    state = new_game(deck=(STRIKE_RED.key,), cards=CARDS,
                     relics=(MEAT_ON_THE_BONE,), enemy_hp=1,
                     player_hp=1, player_max_hp=3, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.winner, result.player_hp, result.player_max_hp) == (
        "player", 3, 3)


def test_meat_on_the_bone_is_registered_and_encodes_hp_condition():
    assert RELICS[MEAT_ON_THE_BONE.key] is MEAT_ON_THE_BONE
    tokens = mechanic_tokens(MEAT_ON_THE_BONE)
    assert any(token.trigger == Trigger.PRE_VICTORY for token in tokens)
    assert any(token.kind == 70 and token.resource == Resource.PLAYER_HP
               for token in tokens)
    assert any(token.effect_type == EffectType.HEAL_TO_HP
               and token.resource == Resource.PLAYER_HP for token in tokens)
