from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EnemyDefinition, PlayCard, Resource,
                           Target, new_game, step)
from spire_rl.game.content.board_game.cards import CATALYST
from spire_rl.game.content.board_game.cards.catalyst import UPGRADED


def test_catalyst_doubles_poison_then_exhausts():
    state = new_game(deck=(CATALYST.key,), cards={CATALYST.key: CATALYST}, hand_size=1)
    state.enemy_poison = 4
    result = step(state, PlayCard(0))
    assert (result.enemy_poison, result.exhaust_pile) == (8, [CATALYST.key])


def test_upgraded_catalyst_triples_poison():
    assert CATALYST.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    state.enemy_poison = 4
    assert step(state, PlayCard(0)).enemy_poison == 12


def test_catalyst_multiplies_only_chosen_enemys_existing_poison():
    for card, multiplier in ((CATALYST, 2), (UPGRADED, 3)):
        state = new_game(deck=(), cards={card.key: card}, enemies=(
            EnemyDefinition("first", 10, 0), EnemyDefinition("second", 10, 0)))
        state.hand = [card.key]
        state.enemy_poison = 1
        state.enemy_members[1].poison = 2
        result = step(state, PlayCard(0, enemy_index=1))
        assert [enemy.poison for enemy in result.enemy_members] == [1, 2 * multiplier]
        assert result.exhaust_pile == [card.key]

        effect = next(token for token in mechanic_tokens(card)
                      if token.kind == 5 and token.effect_type == EffectType.MULTIPLY_POISON)
        assert effect.target == Target.ENEMY
        assert effect.resource == Resource.ENEMY_POISON
        assert effect.amount == log1p(multiplier)


def test_catalyst_respects_zero_poison_and_shared_token_pool():
    for initial, expected in ((0, 0), (12, 30)):
        state = new_game(deck=(), cards={UPGRADED.key: UPGRADED})
        state.hand = [UPGRADED.key]
        state.enemy_poison = initial
        assert step(state, PlayCard(0)).enemy_poison == expected
