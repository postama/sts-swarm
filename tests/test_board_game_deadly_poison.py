from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EnemyDefinition, PlayCard, Resource,
                           Target, new_game, step)
from spire_rl.game.content.board_game.cards import DEADLY_POISON
from spire_rl.game.content.board_game.cards.deadly_poison import UPGRADED


def test_deadly_poison_adds_one_poison():
    state = new_game(deck=(DEADLY_POISON.key,), cards={DEADLY_POISON.key: DEADLY_POISON}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_poison, result.energy) == (1, 2)


def test_upgraded_deadly_poison_costs_zero():
    assert DEADLY_POISON.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_poison, result.energy) == (1, 3)


def test_deadly_poison_targets_one_enemy_and_keeps_poison_quantity():
    for card, cost in ((DEADLY_POISON, 1), (UPGRADED, 0)):
        state = new_game(deck=(), cards={card.key: card}, enemies=(
            EnemyDefinition("first", 10, 0), EnemyDefinition("second", 10, 0)))
        state.hand = [card.key]
        result = step(state, PlayCard(0, enemy_index=1))
        assert [enemy.poison for enemy in result.enemy_members] == [0, 1]
        assert result.energy == state.energy - cost

        poison = next(token for token in mechanic_tokens(card)
                      if token.kind == 5 and token.effect_type == EffectType.APPLY_POISON)
        assert poison.target == Target.ENEMY
        assert poison.resource == Resource.ENEMY_POISON
        assert poison.amount == log1p(1)
