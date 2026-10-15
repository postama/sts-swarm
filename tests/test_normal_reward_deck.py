"""Source physical card reward pools, Golden Tickets, and rotation."""

from collections import Counter

import pytest

from spire_rl.game import BoardGameClass
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.normal_reward_deck import (COMMON_CARDS, UNCOMMON_CARDS,
                                               draw_normal_offer,
                                               golden_ticket_key,
                                               remove_normal_reward_copy,
                                               shuffled_normal_reward_deck)


@pytest.mark.parametrize("character,common_count,uncommon_count", (
    (BoardGameClass.IRONCLAD, 15, 28),
    (BoardGameClass.SILENT, 13, 32),
    (BoardGameClass.DEFECT, 15, 27),
    (BoardGameClass.WATCHER, 13, 32),
))
def test_source_pool_has_two_commons_one_uncommon_and_two_tickets(
        character, common_count, uncommon_count):
    assert len(set(COMMON_CARDS[character])) == common_count
    assert len(set(UNCOMMON_CARDS[character])) == uncommon_count
    deck = shuffled_normal_reward_deck(character, 17)
    counts = Counter(deck)
    assert counts[golden_ticket_key(character)] == 2
    assert all(counts[key] == 2 for key in COMMON_CARDS[character])
    assert all(counts[key] == 1 for key in UNCOMMON_CARDS[character])
    assert len(deck) == 2 + 2 * common_count + uncommon_count
    assert deck == shuffled_normal_reward_deck(character, 17)
    assert (set(COMMON_CARDS[character]) | set(UNCOMMON_CARDS[character])) - set(CARDS) == (
        {"BGCarveReality"} if character == BoardGameClass.WATCHER else set())


def test_defect_claw_pack_replaces_standard_claw_copies():
    deck = shuffled_normal_reward_deck(BoardGameClass.DEFECT, 4,
                                       claw_pack_count=3)
    assert deck.count("BGClaw") == 0
    assert deck.count("BGClaw2") == 3
    with pytest.raises(ValueError, match="Claw pack"):
        shuffled_normal_reward_deck(BoardGameClass.DEFECT, 4,
                                    claw_pack_count=1)


def test_golden_ticket_rotates_then_draws_rare_and_claim_removes_physical_copy():
    deck = ("BGDeflect", "BGGoldenTicket_G", "BGAccuracy")
    rare = ("BGDoppelganger", "BGAdrenaline")
    options, rotated, rotated_rare = draw_normal_offer(deck, rare)
    assert options == ("BGDeflect", "BGDoppelganger", "BGAccuracy")
    assert rotated == deck
    assert rotated_rare == ("BGAdrenaline", "BGDoppelganger")
    assert remove_normal_reward_copy(rotated, "BGDeflect") == (
        "BGGoldenTicket_G", "BGAccuracy")
    with pytest.raises(ValueError, match="normal reward deck"):
        remove_normal_reward_copy(rotated, "BGAdrenaline")
