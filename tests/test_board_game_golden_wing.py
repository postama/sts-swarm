"""Golden Wing's two source choices resolve through shared run effects."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import DEFEND_RED, STRIKE_RED
from spire_rl.game.content.board_game.events import EVENTS, GOLDEN_WING
from spire_rl.game.content.board_game.relics import ECTOPLASM


def test_golden_wing_purges_chosen_card_after_two_normal_damage():
    cards = {card.key: card for card in (STRIKE_RED, DEFEND_RED)}
    room = enter_room(new_run((STRIKE_RED.key, DEFEND_RED.key), cards,
                              player_hp=5), RoomKind.EVENT)
    result = choose_event_option(start_event(room, GOLDEN_WING), "purge",
                                 remove_card_indices=(1,))
    assert (result.player_hp, result.deck) == (3, (STRIKE_RED.key,))
    assert result.event_resolved
    assert room.deck == (STRIKE_RED.key, DEFEND_RED.key)


def test_golden_wing_purge_damage_uses_block_before_hp():
    cards = {card.key: card for card in (STRIKE_RED, DEFEND_RED)}
    for block, expected_hp, expected_block in ((3, 5, 1), (1, 4, 0)):
        room = enter_room(new_run((STRIKE_RED.key, DEFEND_RED.key), cards,
                                  player_hp=5, player_block=block),
                          RoomKind.EVENT)
        result = choose_event_option(start_event(room, GOLDEN_WING), "purge",
                                     remove_card_indices=(1,))
        assert (result.player_hp, result.player_block) == (
            expected_hp, expected_block)
        assert result.deck == (STRIKE_RED.key,)


def test_golden_wing_gold_choice_respects_ectoplasm():
    room = enter_room(new_run((), {}, player_hp=5, gold=1,
                              relics=(ECTOPLASM,)), RoomKind.EVENT)
    result = choose_event_option(start_event(room, GOLDEN_WING), "gold")
    assert (result.player_hp, result.gold) == (5, 1)


def test_golden_wing_is_registered_with_hp_deck_gold_tradeoff():
    assert EVENTS[GOLDEN_WING.key] is GOLDEN_WING
    assert [option.key for option in GOLDEN_WING.options] == ["purge", "gold"]
    tokens = mechanic_tokens(GOLDEN_WING)
    assert sum(token.kind == 190 for token in tokens) == 2
    assert any(token.effect_type == EffectType.TAKE_NORMAL_DAMAGE
               and token.resource == Resource.PLAYER_HP for token in tokens)
    assert any(token.effect_type == EffectType.TAKE_NORMAL_DAMAGE
               and token.resource == Resource.PLAYER_BLOCK for token in tokens)
    assert any(token.effect_type == EffectType.REMOVE_MASTER_DECK_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_GOLD
               and token.resource == Resource.PLAYER_GOLD for token in tokens)
