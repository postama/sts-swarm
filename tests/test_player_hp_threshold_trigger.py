import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, PlayCard, RelicDefinition,
                           Resource, Target, Trigger, TriggeredEffect,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_RED


RELIC = RelicDefinition("heal-to-threshold-test", (
    TriggeredEffect(Trigger.VICTORY, 1.0, (
        Effect(EffectType.HEAL_TO_HP, 4, Target.SELF),
    ), max_player_hp_exclusive=4),
))


@pytest.mark.parametrize(("hp", "max_hp", "expected"), (
    (1, 6, 4), (3, 6, 4), (4, 6, 4), (5, 6, 5), (1, 3, 3),
))
def test_victory_threshold_heals_only_to_floor(hp, max_hp, expected):
    state = new_game(deck=(STRIKE_RED.key,), cards=CARDS,
                     relics=(RELIC,), enemy_hp=1, player_hp=hp,
                     player_max_hp=max_hp, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.winner, result.player_hp) == ("player", expected)


def test_hp_threshold_and_heal_floor_are_encoded_and_validated():
    tokens = mechanic_tokens(RELIC)
    assert any(token.kind == 70 and token.resource == Resource.PLAYER_HP
               for token in tokens)
    assert any(token.effect_type == EffectType.HEAL_TO_HP
               and token.resource == Resource.PLAYER_HP for token in tokens)
    assert mechanic_tokens(RelicDefinition("other-floor", (
        TriggeredEffect(Trigger.VICTORY, 1.0, (
            Effect(EffectType.HEAL_TO_HP, 5, Target.SELF),
        ), max_player_hp_exclusive=5),
    ))) != tokens
    with pytest.raises(ValueError, match="player HP limit"):
        TriggeredEffect(Trigger.VICTORY, 1.0, (), max_player_hp_exclusive=0)
    with pytest.raises(ValueError, match="healing to HP"):
        Effect(EffectType.HEAL_TO_HP, 0, Target.SELF)
