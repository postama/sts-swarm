from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EnemyDefinition,
                           PlayCard, Resource, Target, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import BOUNCING_FLASK
from spire_rl.game.content.board_game.cards.bouncing_flask import UPGRADED


def test_bouncing_flask_hits_only_enemy_twice():
    state = new_game(deck=(BOUNCING_FLASK.key,), cards={BOUNCING_FLASK.key: BOUNCING_FLASK},
                     hand_size=1)
    result = step(state, PlayCard(0))
    assert legal_actions(result) == (ChooseEnemyTarget(0),)
    result = step(result, ChooseEnemyTarget(0))
    result = step(result, ChooseEnemyTarget(0))
    assert (result.enemy_poison, result.energy) == (2, 1)


def test_upgraded_bouncing_flask_hits_three_times():
    assert BOUNCING_FLASK.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    pending = step(state, PlayCard(0))
    for _ in range(3):
        pending = step(pending, ChooseEnemyTarget(0))
    assert pending.enemy_poison == 3


def test_each_bounce_can_choose_a_different_living_enemy():
    state = new_game(deck=(), cards={BOUNCING_FLASK.key: BOUNCING_FLASK},
                     enemies=(EnemyDefinition("first", 8, 0),
                              EnemyDefinition("second", 8, 0)))
    state.hand = [BOUNCING_FLASK.key]
    pending = step(state, PlayCard(0))
    assert set(legal_actions(pending)) == {ChooseEnemyTarget(0), ChooseEnemyTarget(1)}
    first = step(pending, ChooseEnemyTarget(1))
    assert (first.enemy_poison, first.enemy_members[1].poison) == (0, 1)
    assert set(legal_actions(first)) == {ChooseEnemyTarget(0), ChooseEnemyTarget(1)}
    second = step(first, ChooseEnemyTarget(0))
    assert (second.enemy_poison, second.enemy_members[1].poison) == (1, 1)


def test_bounces_encode_independent_chosen_poison_targets():
    for card, count in ((BOUNCING_FLASK, 2), (UPGRADED, 3)):
        tokens = mechanic_tokens(card)
        assert sum(token.effect_type == EffectType.APPLY_POISON
                   and token.target == Target.CHOSEN_ENEMY for token in tokens) == count


def test_bounces_keep_poison_quantity_and_separate_target_choices():
    for card, count in ((BOUNCING_FLASK, 2), (UPGRADED, 3)):
        state = new_game(deck=(), cards={card.key: card},
                         enemies=(EnemyDefinition("first", 8, 0),
                                  EnemyDefinition("second", 8, 0)))
        state.hand = [card.key]
        pending = step(state, PlayCard(0))
        for index in (0, 1, 0)[:count]:
            pending = step(pending, ChooseEnemyTarget(index))
        assert [enemy.poison for enemy in pending.enemy_members] == [count - 1, 1]
        assert pending.energy == state.energy - 2
        assert all(not isinstance(action, ChooseEnemyTarget)
                   for action in legal_actions(pending))

        effects = [token for token in mechanic_tokens(card) if token.kind == 5]
        assert len(effects) == count
        assert all(token.resource == Resource.ENEMY_POISON and
                   token.target == Target.CHOSEN_ENEMY and
                   token.amount == log1p(1) for token in effects)
