"""N'loth's payment paths under the board-game Prismatic Daily modifier."""

import pytest

from spire_rl.game import (BoardGameClass, CardRewardSource, DailyModifier,
                           RoomKind, RunMode, claim_rare_card_choice,
                           choose_event_option, enter_room,
                           finish_neow_daily_blessing, new_run, start_event,
                           start_neow_daily_blessing)
from spire_rl.game.content.board_game.cards import (ADRENALINE, BACKFLIP,
                                                     FEED, SEEK, ZAP)
from spire_rl.game.content.board_game.events import NLOTH
from spire_rl.game.content.board_game.potions import BLOCK_POTION
from spire_rl.game.content.board_game.relics import ANCHOR, PRISMATIC_SHARD


SOURCES = (BoardGameClass.IRONCLAD, BoardGameClass.SILENT,
           BoardGameClass.DEFECT)


def _started(*, potions=()):
    run = new_run((), {}, player_hp=10, character=BoardGameClass.IRONCLAD,
                  relics=(ANCHOR,), potions=potions, run_mode=RunMode.DAILY,
                  daily_modifiers=frozenset({DailyModifier.PRISMATIC_SHARD}),
                  rare_reward_deck=(FEED.key,),
                  other_normal_reward_decks={
                      BoardGameClass.SILENT: (BACKFLIP.key,),
                      BoardGameClass.DEFECT: (ZAP.key,)},
                  other_rare_reward_decks={
                      BoardGameClass.SILENT: (ADRENALINE.key,),
                      BoardGameClass.DEFECT: (SEEK.key,)})
    run = finish_neow_daily_blessing(start_neow_daily_blessing(run))
    return start_event(enter_room(run, RoomKind.EVENT), NLOTH)


def test_hidden_relic_payment_precedes_mixed_rare_offer():
    state = _started()
    assert state.relics == (ANCHOR, PRISMATIC_SHARD)
    assert state.event_hidden_relic_index == 0
    offered = choose_event_option(state, "give_relic",
                                  rare_reward_sources=SOURCES)
    assert offered.relics == (PRISMATIC_SHARD,)
    assert offered.pending_rare_card_options == (
        FEED.key, ADRENALINE.key, SEEK.key)
    assert offered.pending_rare_card_sources == tuple(
        CardRewardSource(source, rare=True) for source in SOURCES)
    claimed = claim_rare_card_choice(offered, 1)
    assert claimed.deck == (ADRENALINE.key,)
    assert claimed.other_rare_reward_decks[BoardGameClass.SILENT] == ()
    assert claimed.rare_reward_deck == (FEED.key,)


def test_random_rare_from_potion_trade_keeps_its_single_card_rule():
    state = _started(potions=(BLOCK_POTION,))
    with pytest.raises(ValueError, match="does not offer a rare card choice"):
        choose_event_option(state, "give_potion", pay_potion_index=0,
                            rare_reward_sources=SOURCES)
    gained = choose_event_option(state, "give_potion", pay_potion_index=0)
    assert gained.potions == ()
    assert gained.deck == (FEED.key,)
    assert gained.rare_reward_deck == ()
    assert gained.other_rare_reward_decks[BoardGameClass.SILENT] == (
        ADRENALINE.key,)
