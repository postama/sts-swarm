"""Target-choice continuations place a played card exactly once."""

from spire_rl.game import (CardDefinition, ChooseEnemyTarget, Effect, EffectType,
                           EnemyDefinition, PlayCard, Target, new_game, step)
from spire_rl.game.content.board_game.orbs import LIGHTNING


CHANNEL_TWICE = CardDefinition("channel_twice_fixture", 1, (
    Effect(EffectType.CHANNEL_ORB, 2, Target.SELF, orb=LIGHTNING),
), exhaust=True)


def test_exhausting_card_with_two_target_choices_moves_to_exhaust_once():
    state = new_game(deck=(), cards={CHANNEL_TWICE.key: CHANNEL_TWICE},
                     enemies=(EnemyDefinition("first", 10, 0),
                              EnemyDefinition("second", 10, 0)),
                     orb_slots=1)
    state.hand = [CHANNEL_TWICE.key]
    state.orbs = [LIGHTNING]

    first = step(state, PlayCard(0))
    assert first.exhaust_pile == []
    second = step(first, ChooseEnemyTarget(0))
    assert second.exhaust_pile == []
    completed = step(second, ChooseEnemyTarget(1))

    assert completed.exhaust_pile == [CHANNEL_TWICE.key]
    assert [enemy.hp for enemy in completed.enemy_members] == [8, 8]
