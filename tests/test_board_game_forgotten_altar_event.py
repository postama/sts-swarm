"""Forgotten Altar reveals a payable relic and preserves its damage rules."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           available_event_options, claim_event_relic,
                           choose_event_option, enter_room, new_run,
                           start_event)
from spire_rl.game.content.board_game.events import EVENTS, FORGOTTEN_ALTAR
from spire_rl.game.content.board_game.relics import (ANCHOR, FUSION_HAMMER,
                                                      OLD_COIN)


def _started(*, relics=(), hp=8, block=0, curse_deck=("BGInjury",)):
    return start_event(enter_room(new_run(
        (), {}, player_hp=hp, player_max_hp=10, player_block=block,
        relics=relics, relic_deck=(OLD_COIN.key,),
        relic_catalog={OLD_COIN.key: OLD_COIN},
        curse_deck=curse_deck), RoomKind.EVENT), FORGOTTEN_ALTAR)


def test_offer_pays_the_revealed_relic_before_equipping_reward():
    state = _started(relics=(FUSION_HAMMER, ANCHOR))
    assert state.event_revealed_relic_index == 1
    assert available_event_options(state) == (
        "offer_relic", "shed_blood", "smash")
    pending = choose_event_option(state, "offer_relic")
    assert pending.relics == (FUSION_HAMMER,)
    assert pending.pending_event_relic_key == OLD_COIN.key
    claimed = claim_event_relic(pending)
    assert claimed.relics == (FUSION_HAMMER, OLD_COIN)
    assert claimed.gold == 10


def test_no_payable_relic_disables_only_the_trade():
    state = _started(relics=(FUSION_HAMMER,))
    assert state.event_revealed_relic_index is None
    assert available_event_options(state) == ("shed_blood", "smash")


def test_shed_blood_uses_block_and_does_not_change_maximum_hp():
    state = choose_event_option(_started(block=1), "shed_blood")
    assert state.player_block == 0
    assert state.player_hp == 7
    assert state.player_max_hp == 10


def test_smash_obtains_and_rotates_curse():
    state = choose_event_option(_started(curse_deck=("BGInjury", "BGDecay")),
                                "smash")
    assert state.deck == ("BGInjury",)
    assert state.curse_deck == ("BGDecay", "BGInjury")


def test_catalog_and_encoder_expose_relic_choice_and_effect_order():
    assert EVENTS[FORGOTTEN_ALTAR.key] is FORGOTTEN_ALTAR
    assert FORGOTTEN_ALTAR.locks_relic_activation
    tokens = mechanic_tokens(FORGOTTEN_ALTAR)
    assert sum(token.kind == 190 for token in tokens) == 3
    assert any(token.kind == 206 and token.resource == Resource.OWNED_RELICS
               for token in tokens)
    payment = next(index for index, token in enumerate(tokens)
                   if token.effect_type == EffectType.PAY_REVEALED_RELIC)
    reward = next(index for index, token in enumerate(tokens)
                  if token.effect_type == EffectType.GAIN_RANDOM_RELIC)
    assert payment < reward
    assert any(token.effect_type == EffectType.TAKE_NORMAL_DAMAGE
               and token.resource == Resource.PLAYER_HP for token in tokens)
