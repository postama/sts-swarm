"""Neow opens a physical card choice before the blessing options."""

import pytest

from spire_rl.game import (BoardGameClass, RoomKind, RunRegion,
                           claim_normal_card_choice, enter_room, new_run,
                           offer_neow_starting_card)


def test_neow_initial_choice_draws_physical_preview_and_claims_one_card():
    run = new_run((), {}, player_hp=10, character=BoardGameClass.SILENT,
                  normal_reward_deck=("BGDeflect", "BGGoldenTicket_G",
                                      "BGDeflect", "BGAccuracy"),
                  rare_reward_deck=("BGDoppelganger", "BGAdrenaline"))
    offered = offer_neow_starting_card(run)
    assert offered.neow_starting_card_offered
    assert offered.pending_normal_card_packs == 1
    assert offered.pending_normal_card_options == (
        "BGDeflect", "BGDoppelganger", "BGDeflect")
    assert offered.rare_reward_deck == ("BGAdrenaline", "BGDoppelganger")
    with pytest.raises(ValueError, match="normal card packs"):
        enter_room(offered, RoomKind.COMBAT)

    claimed = claim_normal_card_choice(offered, 0)
    assert claimed.deck == ("BGDeflect",)
    assert claimed.pending_normal_card_packs == 0
    assert claimed.normal_reward_deck == ("BGAccuracy", "BGGoldenTicket_G")
    assert run.deck == () and run.normal_reward_deck[0] == "BGDeflect"
    with pytest.raises(ValueError, match="only be offered once"):
        offer_neow_starting_card(claimed)


@pytest.mark.parametrize("kwargs", (
    {"region": RunRegion.CITY},
    {"floor_number": 2},
))
def test_neow_initial_choice_only_at_run_start(kwargs):
    run = new_run((), {}, player_hp=10, character=BoardGameClass.SILENT,
                  **kwargs)
    with pytest.raises(ValueError, match="only be offered once"):
        offer_neow_starting_card(run)
