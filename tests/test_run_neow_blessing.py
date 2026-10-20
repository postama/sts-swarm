"""Source blessing cards resolve through shared run mechanics."""

from dataclasses import replace

import pytest

from spire_rl.encoding.entity_encoder import (SemanticEntityEncoder,
                                               mechanic_tokens)
from spire_rl.game import (BoardGameClass, EffectType, Resource, RoomKind, RunMode,
                           choose_neow_blessing, claim_pending_curse,
                           claim_rare_card_choice,
                           claim_event_relic, claim_normal_card_choice,
                           enter_room, new_run, offer_neow_blessing,
                           offer_neow_starting_card)
from spire_rl.game.content.board_game.relics import OLD_COIN
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.neow import (NEOW_BLESSING_CARDS, draw_neow_blessing,
                                neow_card_options)


def _ready_run(**kwargs):
    run = new_run((), {}, player_hp=10, character=BoardGameClass.SILENT,
                  normal_reward_deck=("BGDeflect", "BGAccuracy", "BGDeflect", "BGAccuracy"),
                  rare_reward_deck=("BGDoppelganger", "BGAdrenaline",
                                    "BGStormOfSteel"), **kwargs)
    return claim_normal_card_choice(offer_neow_starting_card(run), 0)


def _with_card(card: str, **kwargs):
    return replace(_ready_run(**kwargs),
                   neow_blessing_options=neow_card_options(card),
                   neow_blessing_offered=True)


def test_all_source_blessing_cards_decode_to_three_typed_options():
    assert len(NEOW_BLESSING_CARDS) == 20
    assert len(set(NEOW_BLESSING_CARDS)) == 20
    for card in NEOW_BLESSING_CARDS:
        options = neow_card_options(card)
        assert len(options) == 3
        assert all(option.rewards for option in options)
    assert neow_card_options("-5 -? G!")[2].drawback.type == EffectType.LOSE_GOLD_UP_TO
    assert tuple(effect.type for effect in neow_card_options("-r -P CW")[2].rewards) == (
        EffectType.OFFER_NORMAL_CARD_PACKS, EffectType.GAIN_GOLD)


def test_blessing_model_input_preserves_order_and_typed_magnitudes():
    hp_and_gold = neow_card_options("-= -t DX")[2]
    tokens = mechanic_tokens(hp_and_gold)
    assert [token.effect_type for token in tokens if token.effect_type] == [
        EffectType.LOSE_HP, EffectType.GAIN_GOLD]
    assert tokens.index(next(token for token in tokens
                             if token.effect_type == EffectType.LOSE_HP)) < tokens.index(
        next(token for token in tokens if token.effect_type == EffectType.GAIN_GOLD))
    assert any(token.amount for token in tokens if token.effect_type == EffectType.LOSE_HP)
    assert any(token.amount for token in tokens if token.effect_type == EffectType.GAIN_GOLD)
    cursed = mechanic_tokens(neow_card_options("-u -P C!")[2])
    assert [token.effect_type for token in cursed if token.effect_type] == [
        EffectType.OFFER_RARE_CARD_CHOICE, EffectType.OFFER_RARE_CARD_CHOICE,
        EffectType.DRAW_ROTATING_CURSE,
        EffectType.OBTAIN_PENDING_CURSE]
    assert any(token.effect_type == EffectType.OFFER_RARE_CARD_CHOICE
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in cursed)
    assert SemanticEntityEncoder()(hp_and_gold).shape == (64,)


def test_blessing_draw_is_deterministic_and_blocks_room_until_chosen():
    run = _ready_run(event_seed=99, neow_seed=42)
    offered = offer_neow_blessing(run)
    expected, next_state = draw_neow_blessing(run.neow_rng_state)
    assert offered.neow_blessing_options == expected
    assert offered.neow_rng_state == next_state
    assert offered.event_rng_state == run.event_rng_state
    assert run.neow_blessing_options == ()
    with pytest.raises(ValueError, match="choose Neow blessing"):
        enter_room(offered, RoomKind.COMBAT)
    with pytest.raises(ValueError, match="opening card choice"):
        offer_neow_blessing(offered)


def test_blessing_choice_requires_an_active_neow_offer():
    ready = _ready_run()
    option = neow_card_options("-= -t DX")
    with pytest.raises(ValueError, match="active Neow blessing"):
        choose_neow_blessing(replace(ready, neow_blessing_options=option), 0)
    offered = replace(ready, neow_blessing_offered=True,
                      neow_blessing_options=option)
    with pytest.raises(ValueError, match="active Neow blessing"):
        choose_neow_blessing(replace(offered, run_mode=RunMode.DAILY), 0)
    with pytest.raises(ValueError, match="active Neow blessing"):
        choose_neow_blessing(replace(offered, current_room=RoomKind.COMBAT), 0)
    assert choose_neow_blessing(offered, 0).neow_blessing_options == ()


def test_blessing_gold_and_gold_drawback_use_shared_quantities():
    five = choose_neow_blessing(_with_card("-5 -? G!", gold=2), 0)
    assert five.gold == 7
    assert five.neow_blessing_options == ()
    risk = choose_neow_blessing(_with_card("-5 -? G!", gold=2), 2)
    assert risk.gold == 0
    assert risk.pending_rare_card_options == (
        "BGDoppelganger", "BGAdrenaline", "BGStormOfSteel")
    assert claim_rare_card_choice(risk, 0).deck[-1] == "BGDoppelganger"


def test_blessing_hp_loss_and_transform_resolve_in_order():
    run = _with_card("-r -t DX", gold=0)
    chosen = choose_neow_blessing(run, 2)
    assert chosen.player_hp == 8
    assert chosen.gold == 10
    assert chosen.deck == run.deck
    transformed = choose_neow_blessing(run, 1, card_indices=(0,))
    assert len(transformed.deck) == len(run.deck)
    assert transformed.deck != run.deck


def test_blessing_curse_waits_until_card_reward_is_claimed():
    run = _with_card("-u -P C!", curse_deck=("BGInjury",))
    chosen = choose_neow_blessing(run, 2)
    assert chosen.pending_rare_card_options
    assert chosen.pending_drawn_curse_key is None
    assert chosen.curse_deck == run.curse_deck
    with pytest.raises(ValueError, match="Neow reward"):
        claim_pending_curse(chosen)
    claimed = claim_rare_card_choice(chosen, 0)
    with pytest.raises(ValueError, match="Neow Curse"):
        enter_room(claimed, RoomKind.COMBAT)
    cursed = claim_pending_curse(claimed)
    assert cursed.deck[-1] == "BGInjury"
    assert not cursed.neow_curse_wait_for_rewards
    assert cursed.curse_deck == ()


def test_blessing_relic_draw_uses_physical_relic_and_equip_effect():
    run = _with_card("-= -? G%", relic_deck=(OLD_COIN.key,),
                     relic_catalog={OLD_COIN.key: OLD_COIN}, gold=5)
    chosen = choose_neow_blessing(run, 2)
    assert chosen.gold == 2
    assert chosen.pending_event_relic_key == OLD_COIN.key
    equipped = claim_event_relic(chosen)
    assert equipped.gold == 12
    assert OLD_COIN not in equipped.relics


def test_every_source_option_can_be_selected_from_a_playable_start():
    base = _ready_run(gold=5)
    base = replace(base, deck=("BGDeflect",) * 6,
                   cards={"BGDeflect": CARDS["BGDeflect"]})
    for card in NEOW_BLESSING_CARDS:
        offered = replace(base, neow_blessing_options=neow_card_options(card),
                          neow_blessing_offered=True)
        for index, option in enumerate(offered.neow_blessing_options):
            effect = option.rewards[0]
            indices = (tuple(range(effect.amount))
                       if effect.type in (EffectType.REMOVE_MASTER_DECK_CARDS,
                                          EffectType.TRANSFORM_MASTER_DECK_CARDS,
                                          EffectType.UPGRADE_MASTER_DECK_CARDS)
                       else None)
            chosen = choose_neow_blessing(offered, index, card_indices=indices)
            assert chosen.neow_blessing_options == ()
