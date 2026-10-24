"""Draw triggers can match a semantic card tag or a card kind."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, CardTag, Effect,
                           EffectType, PotionDefinition, PowerDefinition, Target,
                           Trigger, TriggeredEffect, UsePotion, new_game, step)
from spire_rl.game.engine import _resolve


DRAW = PotionDefinition("draw", (Effect(EffectType.DRAW_CARDS, 1, Target.SELF),))
POWER = PowerDefinition("status-or-curse-draw", (), (
    TriggeredEffect(Trigger.CARD_DRAW, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    ), drawn_card_kinds=(CardKind.CURSE,),
       drawn_card_tags=(CardTag.BOARD_GAME_STATUS,)),
))
UNTAGGED = CardDefinition("untagged-status", 0, (), card_kind=CardKind.STATUS)
TAGGED = CardDefinition("tagged-status", 0, (), card_kind=CardKind.STATUS,
                        tags=(CardTag.BOARD_GAME_STATUS,))
CURSE = CardDefinition("curse", 0, (), card_kind=CardKind.CURSE)


def test_draw_filter_matches_tag_or_kind_without_matching_every_status():
    cards = {card.key: card for card in (UNTAGGED, TAGGED, CURSE)}
    state = new_game(deck=(), cards=cards, potions=(DRAW, DRAW, DRAW),
                     enemy_attack=0)
    state.draw_pile = [CURSE.key, TAGGED.key, UNTAGGED.key]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER))
    first = step(state, UsePotion(0))
    assert first.block == 0
    second = step(first, UsePotion(0))
    assert second.block == 1
    third = step(second, UsePotion(0))
    assert third.block == 2


def test_draw_filter_tags_are_typed_model_inputs_and_validated():
    tokens = mechanic_tokens(POWER)
    assert any(token.kind == 52 and token.card_kind == CardKind.CURSE
               for token in tokens)
    assert any(token.kind == 301 and token.card_tag == CardTag.BOARD_GAME_STATUS
               for token in tokens)
    with pytest.raises(ValueError, match="card-draw trigger"):
        TriggeredEffect(Trigger.END_TURN, 1.0, (),
                        drawn_card_tags=(CardTag.BOARD_GAME_STATUS,))
    with pytest.raises(ValueError, match="must be unique"):
        TriggeredEffect(Trigger.CARD_DRAW, 1.0, (),
                        drawn_card_tags=(CardTag.BOARD_GAME_STATUS,
                                         CardTag.BOARD_GAME_STATUS))
