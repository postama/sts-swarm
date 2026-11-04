"""Sozu grants Energy but blocks every run potion-gain attempt."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (BoardGameClass, EffectType, EndTurn, Resource,
                           RoomKind, Trigger, UsePotion, enter_room, new_game,
                           new_run, obtain_potion, open_shop,
                           purchase_shop_potion, step)
from spire_rl.game.content.board_game.potions import BLOCK_POTION, ENERGY_POTION
from spire_rl.game.content.board_game.relics import RELICS, SOZU


def test_sozu_grants_one_energy_each_turn_and_allows_existing_potion_use():
    state = new_game(deck=(), relics=(SOZU,), potions=(BLOCK_POTION,),
                     enemy_attack=0)
    assert (state.energy, state.extra_energy_per_turn) == (4, 1)
    used = step(state, UsePotion(0))
    assert (used.block, used.potions) == (2, [])
    second = step(used, EndTurn())
    assert (second.turn, second.energy) == (2, 4)


def test_sozu_prevents_run_potion_gain_and_encodes_both_rules():
    state = new_run((), {}, player_hp=10, relics=(SOZU,),
                    potions=(BLOCK_POTION,))
    assert obtain_potion(state, ENERGY_POTION) is state
    assert state.potions == (BLOCK_POTION,)
    assert RELICS[SOZU.key] is SOZU
    tokens = mechanic_tokens(SOZU)
    assert any(token.effect_type == EffectType.GAIN_ENERGY_PER_TURN
               and token.resource == Resource.ENERGY for token in tokens)
    assert any(token.kind == 159
               and token.trigger == Trigger.POTION_OBTAIN_ATTEMPT
               and token.resource == Resource.OWNED_POTIONS for token in tokens)


def test_sozu_prevents_shop_potion_purchase_without_spending_gold():
    run = new_run((), {}, player_hp=10, gold=10,
                  character=BoardGameClass.IRONCLAD, relics=(SOZU,),
                  relic_deck=("BGAnchor", "BGAkabeko", "BGBlood Vial"),
                  potion_deck=("BGBlock Potion", "BGWeak Potion",
                               "BGEnergy Potion"))
    shop = open_shop(enter_room(run, RoomKind.SHOP))
    with pytest.raises(ValueError, match="prevents potion purchase"):
        purchase_shop_potion(shop, 0)
    assert shop.gold == 10
    assert len(shop.shop_potions) == 3
    assert shop.potions == ()
