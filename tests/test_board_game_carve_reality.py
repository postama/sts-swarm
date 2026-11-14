"""Pinned source: cards/BGPurple/BGCarveReality.java."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EnemyDefinition, PlayCard, Target, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS


def _state(key: str):
    state = new_game(deck=(), cards=CARDS, enemies=(
        EnemyDefinition("first", 6, 0), EnemyDefinition("second", 6, 0)),
        player_hp=20)
    state.hand = [key]
    return state


def test_carve_reality_optional_second_different_enemy():
    state = _state("BGCarveReality")
    assert {action.other_enemy_index for action in legal_actions(state)
            if isinstance(action, PlayCard) and action.enemy_index == 0} == {None, 1}
    two = step(state, PlayCard(0, enemy_index=0, other_enemy_index=1))
    assert (two.enemy_hp, two.energy) == (3, 1)
    two.switch_enemy(1)
    assert two.enemy_hp == 3
    one = step(state, PlayCard(0, enemy_index=0))
    one.switch_enemy(1)
    assert one.enemy_hp == 6


def test_carve_reality_upgrade_and_model_inputs():
    card = CARDS["BGCarveReality"]
    upgraded = CARDS["BGCarveReality+"]
    assert (card.cost, upgraded.cost) == (2, 2)
    assert [effect.amount for effect in card.effects] == [3, 3]
    assert [effect.amount for effect in upgraded.effects] == [4, 4]
    assert [effect.target for effect in card.effects] == [Target.ENEMY, Target.OTHER_ENEMY]
    assert [(token.target, token.amount) for token in mechanic_tokens(card)
            if token.effect_type] == [
                (Target.ENEMY, math.log1p(3)),
                (Target.OTHER_ENEMY, math.log1p(3)),
            ]


def test_carve_reality_second_enemy_resolves_after_first_defeat_with_own_defenses():
    enemies = (EnemyDefinition("first", 3, 0),
               EnemyDefinition("blocked", 6, 0),
               EnemyDefinition("vulnerable", 6, 0))
    state = new_game(deck=(), cards=CARDS, enemies=enemies)
    state.hand = ["BGCarveReality"]
    state.enemy_members[1].block = 1
    state.enemy_members[2].vulnerable = 1
    assert PlayCard(0, enemy_index=0, other_enemy_index=1) in legal_actions(state)
    blocked = step(state, PlayCard(0, enemy_index=0, other_enemy_index=1))
    assert [enemy.hp for enemy in blocked.enemy_members] == [0, 4, 6]
    assert [enemy.block for enemy in blocked.enemy_members] == [0, 0, 0]

    vulnerable = step(state, PlayCard(0, enemy_index=0, other_enemy_index=2))
    assert [enemy.hp for enemy in vulnerable.enemy_members] == [0, 6, 0]
    assert vulnerable.enemy_members[2].vulnerable == 0
    assert [enemy.hp for enemy in state.enemy_members] == [3, 6, 6]
