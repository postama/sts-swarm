import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EnemyDefinition,
                           Target, UseRelic, legal_actions, new_game, step)
from spire_rl.game.content.board_game.relics import NINJA_SCROLL, RELICS
from spire_rl.game.engine import IllegalAction


def test_ninja_scroll_throws_two_free_shivs_once_per_combat():
    state = new_game(deck=(), relics=(NINJA_SCROLL,), enemy_hp=20, enemy_attack=0)
    state.shivs = 1
    state.shiv_damage_bonus = 2
    pending = step(state, UseRelic(0))
    assert (pending.enemy_hp, pending.shivs, pending.relic_uses) == (20, 1, [1])
    after = step(step(pending, ChooseEnemyTarget(0)), ChooseEnemyTarget(0))
    assert (after.enemy_hp, after.shivs, after.relic_uses) == (18, 1, [1])
    assert (after.attacks_played_this_turn, after.cards_played_this_turn) == (2, 0)
    assert UseRelic(0) not in legal_actions(after)
    with pytest.raises(IllegalAction):
        step(after, UseRelic(0))


def test_ninja_scroll_chooses_each_shiv_target_separately():
    state = new_game(deck=(), relics=(NINJA_SCROLL,),
                     enemies=(EnemyDefinition("first", 10, 0),
                              EnemyDefinition("second", 1, 0)))
    pending = step(state, UseRelic(0))
    assert set(legal_actions(pending)) == {ChooseEnemyTarget(0), ChooseEnemyTarget(1)}
    first = step(pending, ChooseEnemyTarget(1))
    assert (first.enemy_hp, first.enemy_members[1].hp) == (10, 0)
    assert legal_actions(first) == (ChooseEnemyTarget(0),)
    second = step(first, ChooseEnemyTarget(0))
    assert (second.enemy_hp, second.enemy_members[1].hp) == (9, 0)


def test_ninja_scroll_registered_and_encodes_virtual_attacks():
    assert RELICS[NINJA_SCROLL.key] is NINJA_SCROLL
    tokens = mechanic_tokens(NINJA_SCROLL)
    assert any(token.effect_type == EffectType.PLAY_VIRTUAL_ATTACK
               and token.target == Target.CHOSEN_ENEMY for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE for token in tokens)
