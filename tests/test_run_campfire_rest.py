"""Board-game Rest heals 3 HP before relic bonuses."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (Effect, EffectType, RelicDefinition, Resource, Target,
                           RoomKind, Trigger, TriggeredEffect, enter_room,
                           new_run, rest_at_campfire)
from spire_rl.game.content.board_game.cards import CARDS, PARASITE


REST_BONUS = RelicDefinition("rest-bonus", (
    TriggeredEffect(Trigger.CAMPFIRE_REST, 1.0, (
        Effect(EffectType.HEAL, 3, Target.SELF),
    )),
))


def test_rest_heals_three_and_relic_bonus_heals_another_three():
    state = enter_room(new_run((), {}, player_hp=2, player_max_hp=10),
                       RoomKind.CAMPFIRE)
    assert rest_at_campfire(state).player_hp == 5
    with_relic = enter_room(new_run((), {}, player_hp=2, player_max_hp=10,
                                    relics=(REST_BONUS,)), RoomKind.CAMPFIRE)
    assert rest_at_campfire(with_relic).player_hp == 8
    next_campfire = enter_room(rest_at_campfire(with_relic), RoomKind.CAMPFIRE)
    assert rest_at_campfire(next_campfire).player_hp == 10
    assert with_relic.player_hp == 2


def test_rest_bonus_is_encoded_as_healing_at_campfire_rest():
    tokens = mechanic_tokens(REST_BONUS)
    assert any(token.trigger == Trigger.CAMPFIRE_REST for token in tokens)
    assert any(token.effect_type == EffectType.HEAL
               and token.resource == Resource.PLAYER_HP for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(REST_BONUS).shape == (16,)


def test_rest_restriction_blocks_action_and_is_encoded():
    blocker = RelicDefinition("rest-blocker", (), prevents_campfire_rest=True)
    state = enter_room(new_run((), {}, player_hp=2, player_max_hp=10,
                               relics=(REST_BONUS, blocker)), RoomKind.CAMPFIRE)
    with pytest.raises(ValueError, match="disabled"):
        rest_at_campfire(state)
    assert state.player_hp == 2
    tokens = mechanic_tokens(blocker)
    assert any(token.kind == 150 and token.trigger == Trigger.CAMPFIRE_REST
               and token.resource == Resource.PLAYER_HP for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(blocker).shape == (16,)


def test_optional_rest_removal_resolves_removed_card_effect_after_healing():
    offer = RelicDefinition("removal-offer", (
        TriggeredEffect(Trigger.CAMPFIRE_REST, 1.0, (
            Effect(EffectType.OFFER_MASTER_DECK_CARD_REMOVAL, 1, Target.SELF),
        )),
    ))
    state = enter_room(new_run((PARASITE.key,), CARDS, player_hp=1,
                               player_max_hp=10, relics=(offer,)),
                       RoomKind.CAMPFIRE)
    skipped = rest_at_campfire(state)
    chosen = rest_at_campfire(state, remove_card_index=0)
    assert (skipped.player_hp, skipped.deck) == (4, (PARASITE.key,))
    assert (chosen.player_hp, chosen.deck) == (2, ())
    with pytest.raises(ValueError, match="offer"):
        rest_at_campfire(enter_room(new_run((PARASITE.key,), CARDS,
                                            player_hp=1), RoomKind.CAMPFIRE),
                         remove_card_index=0)
    with pytest.raises(IndexError):
        rest_at_campfire(state, remove_card_index=1)
    tokens = mechanic_tokens(offer)
    assert any(token.trigger == Trigger.CAMPFIRE_REST for token in tokens)
    assert any(token.effect_type == EffectType.OFFER_MASTER_DECK_CARD_REMOVAL
               and token.resource == Resource.MASTER_DECK_CARDS
               and token.amount > 0 for token in tokens)


def test_optional_removal_effect_requires_one_self_targeted_card():
    with pytest.raises(ValueError, match="one card"):
        Effect(EffectType.OFFER_MASTER_DECK_CARD_REMOVAL, 2, Target.SELF)
    with pytest.raises(ValueError, match="one card"):
        Effect(EffectType.OFFER_MASTER_DECK_CARD_REMOVAL, 1, Target.ENEMY)


def test_rest_requires_campfire_and_uses_its_one_action():
    state = new_run((), {}, player_hp=2, player_max_hp=10)
    with pytest.raises(ValueError, match="unused campfire"):
        rest_at_campfire(state)
    campfire = enter_room(state, RoomKind.CAMPFIRE)
    rested = rest_at_campfire(campfire)
    assert rested.campfire_action_used
    with pytest.raises(ValueError, match="unused campfire"):
        rest_at_campfire(rested)
    assert enter_room(rested, RoomKind.CAMPFIRE).campfire_action_used is False
