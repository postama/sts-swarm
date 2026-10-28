import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, PlayCard, Resource, Target,
                           new_game, step)
from spire_rl.game.content.board_game.cards import DISARM
from spire_rl.game.content.board_game.cards.disarm import UPGRADED


def test_disarm_applies_two_weak_and_exhausts():
    state = new_game(deck=(DISARM.key,), cards={DISARM.key: DISARM}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_weak, result.exhaust_pile, result.energy) == (2, [DISARM.key], 2)


def test_upgraded_disarm_applies_three_weak():
    assert DISARM.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.enemy_weak == 3


def test_source_disarm_uses_weak_tokens_without_reducing_enemy_strength():
    state = new_game(deck=(DISARM.key,), cards={DISARM.key: DISARM},
                     hand_size=1, enemy_attack=3)
    state.enemy_strength = 2
    played = step(state, PlayCard(0))
    assert (played.enemy_weak, played.enemy_strength) == (2, 2)
    after_turn = step(played, EndTurn())
    assert (after_turn.player_hp, after_turn.enemy_weak,
            after_turn.enemy_strength) == (26, 1, 2)

    for card, amount in ((DISARM, 2), (UPGRADED, 3)):
        assert any(token.kind == 5
                   and token.effect_type == EffectType.APPLY_WEAK
                   and token.target == Target.ENEMY
                   and token.resource == Resource.ENEMY_WEAK
                   and token.amount == math.log1p(amount)
                   for token in mechanic_tokens(card))
