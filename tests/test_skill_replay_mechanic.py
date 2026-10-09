import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, EndTurn,
                           IllegalAction, PlayCard, PotionDefinition,
                           PowerDefinition, ReplayCard, Resource, Target, Trigger,
                           TriggeredEffect, UsePotion, legal_actions, new_game, step)


BURST = PowerDefinition("test-skill-replay", (
    Effect(EffectType.GRANT_SKILL_REPLAY, 1, Target.SELF),
), (
    TriggeredEffect(Trigger.END_TURN, 1.0, (
        Effect(EffectType.CLEAR_SKILL_REPLAY, 0, Target.SELF),
    )),
))
GRANT = PotionDefinition("test-grant-skill-replay", (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=BURST),
))
SKILL = CardDefinition("choose-exhaust-skill", 1, (
    Effect(EffectType.EXHAUST_CHOSEN_CARDS, 1, Target.SELF,
           min_chosen_cards=1),
    Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
))
FIRST = CardDefinition("first-filler", 0, ())
SECOND = CardDefinition("second-filler", 0, ())
STATUS = CardDefinition("playable-status", 1, (), card_kind=CardKind.STATUS)


def test_skill_replay_requests_second_choice_from_updated_hand():
    cards = {card.key: card for card in (SKILL, FIRST, SECOND, STATUS)}
    state = new_game(deck=(), cards=cards, potions=(GRANT,), enemy_attack=0)
    state.hand = [SKILL.key, FIRST.key]
    state.draw_pile = [SECOND.key]
    pending = step(state, UsePotion(0))
    first = step(pending, PlayCard(0, hand_indices=(0,)))
    assert first.hand == [SECOND.key]
    assert first.exhaust_pile == [FIRST.key]
    assert first.pending_skill_replay == SKILL.key
    assert legal_actions(first) == (ReplayCard(hand_indices=(0,)),)
    with pytest.raises(IllegalAction):
        step(first, EndTurn())
    second = step(first, ReplayCard(hand_indices=(0,)))
    assert second.hand == []
    assert second.exhaust_pile == [FIRST.key, SECOND.key]
    assert second.discard_pile == [SKILL.key]
    assert second.energy == pending.energy - 1
    assert second.cards_played_this_turn == 2
    assert second.pending_skill_replay is None


def test_skill_replay_skips_playable_status_and_expires():
    cards = {card.key: card for card in (SKILL, FIRST, SECOND, STATUS)}
    state = new_game(deck=(), cards=cards, potions=(GRANT,), enemy_attack=0)
    state.hand = [STATUS.key]
    pending = step(state, UsePotion(0))
    played = step(pending, PlayCard(0))
    assert played.skill_replays == 1
    assert played.pending_skill_replay is None
    expired = step(played, EndTurn())
    assert expired.skill_replays == 0
    assert BURST.key not in expired.power_stacks


def test_skill_replay_encoder_marks_distinct_timed_resource():
    tokens = mechanic_tokens(BURST)
    assert any(t.effect_type == EffectType.GRANT_SKILL_REPLAY
               and t.resource == Resource.SKILL_REPLAYS for t in tokens)
    assert any(t.trigger == Trigger.END_TURN for t in tokens)
    with pytest.raises(ValueError, match="positive self-targeted"):
        Effect(EffectType.GRANT_SKILL_REPLAY, 0, Target.SELF)
