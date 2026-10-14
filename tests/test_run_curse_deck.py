"""Random Curse acquisition uses physical copies and the shared master deck."""

from collections import Counter
import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, Effect, EffectType, RelicDefinition,
                           Resource, Target, Trigger, TriggeredEffect,
                           equip_relic, new_run)
from spire_rl.game.content.board_game.cards import CLUMSY, INJURY
from spire_rl.game.content.board_game.relics import OMAMORI
from spire_rl.game.curse_deck import (BOARD_GAME_CURSE_DECK, draw_curse_keys,
                                      shuffled_curse_deck)

CURSE_GAIN = RelicDefinition("test-curse-gain", (
    TriggeredEffect(Trigger.EQUIP, 1.0, (
        Effect(EffectType.GAIN_RANDOM_CURSES, 2, Target.SELF),
    )),
))


def test_source_curse_deck_has_physical_copies_and_draws_without_replacement() -> None:
    assert len(BOARD_GAME_CURSE_DECK) == 13
    assert Counter(BOARD_GAME_CURSE_DECK)[INJURY.key] == 2
    assert Counter(BOARD_GAME_CURSE_DECK)[CLUMSY.key] == 2
    deck = shuffled_curse_deck(19)
    assert deck == shuffled_curse_deck(19)
    assert Counter(deck) == Counter(BOARD_GAME_CURSE_DECK)
    drawn, remaining = draw_curse_keys(deck, 2)
    assert drawn == deck[:2]
    assert remaining == deck[2:]
    with pytest.raises(ValueError, match="not enough Curses"):
        draw_curse_keys(remaining, 12)


def test_equip_draws_two_curses_into_physical_master_deck() -> None:
    state = new_run((), {}, player_hp=10,
                    curse_deck=(INJURY.key, CLUMSY.key),
                    curse_catalog={INJURY.key: INJURY, CLUMSY.key: CLUMSY})
    equipped = equip_relic(state, CURSE_GAIN)
    assert equipped.deck == (INJURY.key, CLUMSY.key)
    assert equipped.cards[INJURY.key] is INJURY
    assert equipped.cards[CLUMSY.key] is CLUMSY
    assert equipped.curse_deck == ()
    assert state.deck == ()


def test_omamori_blocks_curse_gain_but_draws_are_spent() -> None:
    state = new_run((), {}, player_hp=10, relics=(OMAMORI,),
                    curse_deck=(INJURY.key, CLUMSY.key),
                    curse_catalog={INJURY.key: INJURY, CLUMSY.key: CLUMSY})
    equipped = equip_relic(state, CURSE_GAIN)
    assert equipped.deck == ()
    assert equipped.curse_deck == ()


def test_curse_gain_encodes_count_card_kind_and_deck_resource() -> None:
    assert any(token.effect_type == EffectType.GAIN_RANDOM_CURSES
               and token.resource == Resource.MASTER_DECK_CARDS
               and token.card_kind == CardKind.CURSE
               and token.amount == math.log1p(2)
               for token in mechanic_tokens(CURSE_GAIN))
    with pytest.raises(ValueError, match="random Curse gain"):
        Effect(EffectType.GAIN_RANDOM_CURSES, 0, Target.SELF)
    with pytest.raises(ValueError, match="random Curse gain"):
        Effect(EffectType.GAIN_RANDOM_CURSES, 2, Target.ENEMY)
