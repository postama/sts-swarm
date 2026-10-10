import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseRetainCards, Effect,
                           EffectType, EndTurn, PowerDefinition, RelicDefinition,
                           Resource, Target, Trigger, TriggeredEffect, UseRelic,
                           legal_actions, new_game, step)


POWER = PowerDefinition("retain-any-number", (), (
    TriggeredEffect(Trigger.END_TURN, 1.0,
                    (Effect(EffectType.GAIN_TEMP_RETAIN_ALL, 0, Target.SELF),)),
), expires_after_end_turn=True)
RELIC = RelicDefinition("retain-relic", (), active_effects=(
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER),
), active_uses_per_combat=1)
CARDS = {key: CardDefinition(key, 0, ()) for key in ("a", "b", "c")}


def test_one_turn_retain_all_allows_any_subset_and_then_expires():
    state = new_game(deck=(), cards=CARDS, relics=(RELIC,),
                     enemy_attack=0, hand_size=1)
    state.hand = ["a", "b", "c"]
    used = step(state, UseRelic(0))
    assert used.power_stacks[POWER.key] == 1
    pending = step(used, EndTurn())
    assert pending.temporary_retain_all
    assert ChooseRetainCards() in legal_actions(pending)
    assert ChooseRetainCards((0, 1, 2)) in legal_actions(pending)
    assert POWER.key not in pending.power_stacks
    retained = step(pending, ChooseRetainCards((0, 1, 2)))
    assert retained.hand == ["a", "b", "c"]
    assert retained.retained_hand_indices == {0, 1, 2}
    assert not retained.temporary_retain_all
    assert UseRelic(0) not in legal_actions(retained)
    next_turn = step(retained, EndTurn())
    assert not next_turn.pending_retain_choice
    assert len(next_turn.hand) == 1 and next_turn.hand[0] in CARDS


def test_temporary_retain_all_uses_distinct_effect_and_end_turn_tokens():
    tokens = mechanic_tokens(POWER)
    assert any(token.effect_type == EffectType.GAIN_TEMP_RETAIN_ALL
               and token.resource == Resource.HAND_CARDS
               and token.trigger == Trigger.END_TURN for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(POWER).shape == (16,)
    with pytest.raises(ValueError, match="retain-all"):
        Effect(EffectType.GAIN_TEMP_RETAIN_ALL, 1, Target.SELF)
