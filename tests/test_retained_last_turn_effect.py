import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           ReplayCard, Resource, Target, new_game, step)
from spire_rl.game.engine import _resolve
from spire_rl.game.definitions import ENERGY_CAP


CARD = CardDefinition(
    "retained-energy", 0,
    (Effect(EffectType.GAIN_ENERGY, 2, Target.SELF,
            requires_retained_last_turn=True),), retain=True,
)


def test_retained_condition_tracks_card_instance_across_identical_hand_copies():
    state = new_game(deck=(), cards={CARD.key: CARD}, enemy_attack=0)
    state.hand = [CARD.key]
    state.draw_pile = [CARD.key]
    after_turn = step(state, EndTurn())
    assert after_turn.hand == [CARD.key, CARD.key]
    assert after_turn.retained_hand_indices == {0}
    fresh_first = step(after_turn, PlayCard(1))
    assert fresh_first.energy == after_turn.energy
    assert fresh_first.retained_hand_indices == {0}
    retained_second = step(fresh_first, PlayCard(0))
    assert retained_second.energy == after_turn.energy + 2
    assert retained_second.retained_hand_indices == set()
    retained_first = step(after_turn, PlayCard(0))
    assert retained_first.energy == after_turn.energy + 2
    assert retained_first.retained_hand_indices == set()
    assert step(retained_first, PlayCard(0)).energy == retained_first.energy


def test_retained_condition_is_explicit_model_input():
    tokens = mechanic_tokens(CARD)
    assert any(token.effect_type == EffectType.GAIN_ENERGY and
               token.resource == Resource.ENERGY and
               token.retained_last_turn_condition == 1 for token in tokens)
    assert SemanticEntityEncoder()(CARD).shape == (64,)


def test_retained_condition_survives_skill_replay():
    state = new_game(deck=(), cards={CARD.key: CARD}, enemy_attack=0)
    state.hand = [CARD.key]
    retained = step(state, EndTurn())
    retained.skill_replays = 1
    pending = step(retained, PlayCard(0))
    assert pending.energy == retained.energy + 2
    assert pending.pending_skill_was_retained_last_turn
    replayed = step(pending, ReplayCard())
    assert replayed.energy == ENERGY_CAP


def test_exhaust_drawn_duplicate_preserves_retained_copy():
    state = new_game(deck=(), cards={CARD.key: CARD}, enemy_attack=0)
    state.hand = [CARD.key, CARD.key]
    state.retained_hand_indices = {0}
    _resolve(state, Effect(EffectType.EXHAUST_DRAWN_CARD_IF_ENERGY, 1,
                           Target.SELF), card=CARD)
    assert state.hand == [CARD.key]
    assert state.retained_hand_indices == {0}


def test_retained_damage_bonus_is_part_of_one_hit_and_explicit_model_input():
    card = CardDefinition("retained-damage", 0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY,
               bonus_if_retained_last_turn=3),), retain=True)
    state = new_game(deck=(), cards={card.key: card}, enemy_hp=12, enemy_attack=0)
    state.hand = [card.key]
    state.enemy_block = 4
    state.enemy_vulnerable = 1
    unretained = step(state, PlayCard(0))
    assert (unretained.enemy_hp, unretained.enemy_block) == (12, 0)
    retained = state.clone()
    retained.retained_hand_indices = {0}
    played = step(retained, PlayCard(0))
    assert (played.enemy_hp, played.enemy_block) == (6, 0)
    assert any(token.kind == 78 and token.effect_type == EffectType.DEAL_DAMAGE
               and token.amount == pytest.approx(math.log1p(3))
               for token in mechanic_tokens(card))
    with pytest.raises(ValueError, match="retained-card bonus"):
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF,
               bonus_if_retained_last_turn=3)
