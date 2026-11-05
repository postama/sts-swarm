from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EnemyDefinition, PlayCard, Resource,
                           Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, TRIP


def test_trip_applies_two_vulnerable_and_exhausts():
    state = new_game(deck=(TRIP.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_vulnerable, result.energy) == (2, 1)
    assert result.exhaust_pile == [TRIP.key]


def test_upgraded_trip_applies_three_vulnerable():
    upgraded = TRIP.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.enemy_vulnerable == 3
    assert result.exhaust_pile == [upgraded.key]


def test_trip_upgrade_still_targets_one_enemy_and_encodes_token_count():
    for card, count in ((TRIP, 2), (TRIP.upgraded(), 3)):
        state = new_game(deck=(), cards=CARDS,
                         enemies=(EnemyDefinition("first", 8, 0),
                                  EnemyDefinition("second", 8, 0)))
        state.hand = [card.key]
        result = step(state, PlayCard(0, enemy_index=1))
        assert [enemy.vulnerable for enemy in result.enemy_members] == [0, count]
        token = next(t for t in mechanic_tokens(card)
                     if t.effect_type == EffectType.APPLY_VULNERABLE)
        assert token.target == Target.ENEMY
        assert token.resource == Resource.ENEMY_VULNERABLE
        assert token.amount == log1p(count)
