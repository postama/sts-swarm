"""Source-style master-deck transforms use the physical card reward deck."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (BoardGameClass, Effect, EffectType, RelicDefinition,
                           Resource, Target, Trigger, TriggeredEffect,
                           equip_relic, new_run)
from spire_rl.game.content.board_game.cards import (ASCENDERS_BANE, CARDS,
                                                     DEFEND_RED, PARASITE,
                                                     STRIKE_RED)


TRANSFORM = RelicDefinition("test-transform", (
    TriggeredEffect(Trigger.EQUIP, 1.0, (
        Effect(EffectType.TRANSFORM_MASTER_DECK_CARDS, 3, Target.SELF),
    )),
), consumed_on_equip=True)


def _run(deck, normal_deck, rare_deck=("BGDoppelganger",)):
    return new_run(deck, CARDS, player_hp=10, character=BoardGameClass.IRONCLAD,
                   normal_reward_deck=normal_deck,
                   rare_reward_deck=rare_deck)


def test_transform_chosen_non_curses_draws_one_replacement_each():
    run = _run((STRIKE_RED.key, PARASITE.key, DEFEND_RED.key,
                STRIKE_RED.key, ASCENDERS_BANE.key),
               ("BGCleave", "BGAnger", "BGFlex"))
    changed = equip_relic(run, TRANSFORM, transform_card_indices=(0, 2, 3))
    assert changed.deck == (PARASITE.key, ASCENDERS_BANE.key,
                            "BGCleave", "BGAnger", "BGFlex")
    assert changed.normal_reward_deck == ()
    assert changed.player_hp == run.player_hp
    assert changed.relics == ()
    assert run.deck[0] == STRIKE_RED.key


def test_transform_excludes_curses_validates_choices_and_auto_selects_short_deck():
    run = _run((STRIKE_RED.key, PARASITE.key, DEFEND_RED.key,
                STRIKE_RED.key, ASCENDERS_BANE.key, DEFEND_RED.key),
               ("BGCleave", "BGAnger", "BGFlex"))
    with pytest.raises(ValueError, match="required number"):
        equip_relic(run, TRANSFORM)
    with pytest.raises(ValueError, match="non-Curse"):
        equip_relic(run, TRANSFORM, transform_card_indices=(0, 1, 2))
    with pytest.raises(ValueError, match="distinct"):
        equip_relic(run, TRANSFORM, transform_card_indices=(0, 0, 2))
    short = _run((PARASITE.key, STRIKE_RED.key), ("BGCleave",))
    result = equip_relic(short, TRANSFORM)
    assert result.deck == (PARASITE.key, "BGCleave")


def test_transform_golden_ticket_draws_rare_and_removes_its_physical_copy():
    run = _run((STRIKE_RED.key,), ("BGGoldenTicket_R",),
               ("BGDoppelganger", "BGAdrenaline"))
    result = equip_relic(run, TRANSFORM)
    assert result.deck == ("BGDoppelganger",)
    assert result.normal_reward_deck == ("BGGoldenTicket_R",)
    assert result.rare_reward_deck == ("BGAdrenaline",)


@pytest.mark.parametrize("ticket", [False, True])
def test_transform_consumes_the_drawn_copy_and_keeps_other_copies_in_order(ticket):
    replacement = "BGCleave"
    normal = (("BGGoldenTicket_R", replacement, "BGFlex") if ticket else
              (replacement, "BGFlex", replacement, "BGAnger"))
    rare = (replacement, "BGAdrenaline", replacement)
    result = equip_relic(_run((STRIKE_RED.key,), normal, rare), TRANSFORM)

    assert result.deck == (replacement,)
    assert result.normal_reward_deck == (normal[1:] + normal[:1] if ticket else normal[1:])
    assert result.rare_reward_deck == (rare[1:] if ticket else rare)


def test_transform_effect_encodes_master_deck_reward_deck_and_count():
    resources = {token.resource for token in mechanic_tokens(TRANSFORM)
                 if token.effect_type == EffectType.TRANSFORM_MASTER_DECK_CARDS}
    assert resources == {Resource.MASTER_DECK_CARDS, Resource.NORMAL_REWARD_CARDS}
    assert any(token.effect_type == EffectType.TRANSFORM_MASTER_DECK_CARDS
               and token.amount == math.log1p(3)
               for token in mechanic_tokens(TRANSFORM))
    with pytest.raises(ValueError, match="transform"):
        Effect(EffectType.TRANSFORM_MASTER_DECK_CARDS, 0, Target.SELF)
