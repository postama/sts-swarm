"""Wheel of Change's six outcomes and post-roll choices."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import (DEFEND_RED, DOUBT, INJURY,
                                                      PAIN, STRIKE_RED)
from spire_rl.game.content.board_game.events import EVENTS, GREMLIN_WHEEL
from spire_rl.game.content.board_game.potions import GAMBLERS_BREW
from spire_rl.game.content.board_game.relics import (ANCHOR, GAMBLING_CHIP,
                                                      THE_ABACUS, TOOLBOX)


def _started(seed, *, relics=(), potions=(), deck=None, block=0,
             curse_deck=(INJURY.key,)):
    if deck is None:
        deck = (STRIKE_RED.key, DEFEND_RED.key)
    return start_event(enter_room(new_run(
        deck, {card.key: card for card in (STRIKE_RED, DEFEND_RED)},
        player_hp=5, player_max_hp=10, player_block=block,
        event_seed=seed, relics=relics, potions=potions,
        curse_deck=curse_deck,
        relic_deck=(ANCHOR.key,), relic_catalog={ANCHOR.key: ANCHOR}),
        RoomKind.EVENT), GREMLIN_WHEEL)


def _spun(seed, **kwargs):
    started = _started(seed, **kwargs)
    assert available_event_options(started) == ("spin",)
    return choose_event_option(started, "spin")


@pytest.mark.parametrize("seed,face,option", (
    (3, 1, "take_1"), (11, 2, "take_2"), (4, 3, "take_3"),
    (1, 4, "take_4"), (6, 5, "take_5"), (0, 6, "take_6"),
))
def test_each_face_exposes_its_own_outcome(seed, face, option):
    spun = _spun(seed)
    assert spun.event_die_face == face and spun.event_die_rolls == (face,)
    assert available_event_options(spun) == (option,)


def test_gold_relic_heal_curse_remove_and_hp_loss():
    assert choose_event_option(_spun(3), "take_1").gold == 4
    relic = choose_event_option(_spun(11), "take_2")
    assert relic.pending_relic_rewards == (ANCHOR.key,)
    assert choose_event_option(_spun(4), "take_3").player_hp == 10
    assert choose_event_option(_spun(1), "take_4").deck[-1] == INJURY.key
    cursed = choose_event_option(_spun(
        1, curse_deck=(INJURY.key, DOUBT.key, PAIN.key)), "take_4")
    assert cursed.deck[-1] == DOUBT.key
    assert cursed.curse_deck == (PAIN.key, DOUBT.key)
    removed = choose_event_option(_spun(6), "take_5",
                                  remove_card_indices=(1,))
    assert removed.deck == (STRIKE_RED.key,)
    empty = choose_event_option(_spun(6, deck=()), "take_5")
    assert empty.deck == () and empty.event_resolved
    hurt = choose_event_option(_spun(0, block=2), "take_6")
    assert hurt.player_hp == 3 and hurt.player_block == 2


def test_die_relics_shift_with_wrap_and_chip_rerolls_once():
    up = choose_event_option(_spun(0, relics=(THE_ABACUS,)), "abacus_6")
    assert up.event_die_face == 1 and up.gold == 4
    down = choose_event_option(_spun(3, relics=(TOOLBOX,)), "toolbox_1")
    assert down.event_die_face == 6 and down.player_hp == 3
    healed = choose_event_option(_spun(11, relics=(THE_ABACUS,)), "abacus_2")
    assert healed.event_die_face == 3 and healed.player_hp == 10
    rerolled = choose_event_option(_spun(3, relics=(GAMBLING_CHIP,)),
                                   "reroll_chip")
    assert rerolled.event_die_rolls == (1, 5)
    assert available_event_options(rerolled) == ("take_5",)
    with pytest.raises(ValueError, match="already used"):
        choose_event_option(rerolled, "reroll_chip")


def test_brew_can_choose_any_result_after_consumption():
    spun = _spun(0, potions=(GAMBLERS_BREW,))
    chosen = choose_event_option(spun, "use_gamblers_brew")
    assert chosen.potions == ()
    assert available_event_options(chosen) == tuple(
        f"brew_{face}" for face in range(1, 7))
    assert choose_event_option(chosen, "brew_1").gold == 4
    assert choose_event_option(chosen, "brew_2").pending_relic_rewards == (
        ANCHOR.key,)


def test_catalog_and_encoder_preserve_six_chances_and_choice_mechanics():
    assert EVENTS[GREMLIN_WHEEL.key] is GREMLIN_WHEEL
    tokens = mechanic_tokens(GREMLIN_WHEEL)
    assert any(token.kind == 221 and token.probability == 1 / 6
               for token in tokens)
    assert sum(token.kind == 222 for token in tokens) >= 6
    for effect, resource in ((EffectType.GAIN_GOLD, Resource.PLAYER_GOLD),
                             (EffectType.GAIN_RANDOM_RELIC_REWARDS,
                              Resource.OWNED_RELICS),
                             (EffectType.HEAL_TO_MAX_HP, Resource.PLAYER_HP),
                             (EffectType.GAIN_SECOND_ROTATING_CURSE_REMOVE_FIRST,
                              Resource.MASTER_DECK_CARDS),
                             (EffectType.REMOVE_MASTER_DECK_CARDS,
                              Resource.MASTER_DECK_CARDS),
                             (EffectType.LOSE_HP, Resource.PLAYER_HP)):
        assert any(token.effect_type == effect and token.resource == resource
                   for token in tokens)
