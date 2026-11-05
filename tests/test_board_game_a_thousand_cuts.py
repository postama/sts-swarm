from math import log1p

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, ChooseDrawPileCards,
                           ChooseEnemyTarget, DiscardCard, Effect, EffectType,
                           EnemyDefinition, PlayCard, PotionDefinition, Target,
                           Trigger, UsePotion, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import A_THOUSAND_CUTS, CARDS, SEEK
from spire_rl.game.content.board_game.powers import A_THOUSAND_CUTS as POWER


DRAW = PotionDefinition("draw", (Effect(EffectType.DRAW_CARDS, 1, Target.SELF),))


@pytest.mark.parametrize("card,damage", (
    (A_THOUSAND_CUTS, 5), (A_THOUSAND_CUTS.upgrade, 7),
))
def test_a_thousand_cuts_damages_on_later_reshuffle(card, damage):
    state = new_game(deck=(), cards=CARDS, potions=(DRAW,),
                     enemy_hp=20, enemy_attack=0)
    state.hand = [card.key]
    state.discard_pile = ["BGStrike_G"]
    powered = step(state, PlayCard(0))
    assert powered.energy == state.energy - 2
    assert powered.power_stacks[POWER.key] == damage
    assert powered.active_powers == [card.key]
    pending = step(powered, UsePotion(0))
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    assert pending.hand == []
    after_draw = step(pending, ChooseEnemyTarget(0))
    assert (after_draw.enemy_hp, after_draw.hand) == (20 - damage, ["BGStrike_G"])


def test_a_thousand_cuts_damages_only_the_selected_row():
    enemies = tuple(EnemyDefinition(f"cuts-{index}", 20, 0)
                    for index in range(3))
    state = new_game(deck=(), cards=CARDS, potions=(DRAW,),
                     enemies=enemies, enemy_rows=(0, 1, 1))
    state.hand = [A_THOUSAND_CUTS.key]
    state.discard_pile = ["BGStrike_G"]
    powered = step(state, PlayCard(0))
    pending = step(powered, UsePotion(0))
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    assert pending.hand == []
    chosen = step(pending, ChooseEnemyTarget(1))
    assert [member.hp for member in chosen.enemy_members] == [20, 15, 15]


def test_a_thousand_cuts_resolves_before_a_drawing_cards_later_effect():
    draw_then_block = CardDefinition("cuts_draw_then_block", 0, (
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
        Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),
    ))
    cards = {**CARDS, draw_then_block.key: draw_then_block}
    state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
    state.hand = [A_THOUSAND_CUTS.key, draw_then_block.key]
    state.discard_pile = ["BGStrike_G"]
    powered = step(state, PlayCard(0))
    pending = step(powered, PlayCard(0))
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    assert (pending.hand, pending.block) == ([], 0)
    chosen = step(pending, ChooseEnemyTarget(0))
    assert (chosen.hand, chosen.block, chosen.enemy_hp) == (["BGStrike_G"], 3, 15)


def test_a_thousand_cuts_after_seek_explicit_shuffle_chooses_row():
    enemies = (EnemyDefinition("seek-first", 20, 0),
               EnemyDefinition("seek-second", 20, 0))
    state = new_game(deck=(), cards=CARDS, enemies=enemies, enemy_rows=(0, 1))
    state.hand = [A_THOUSAND_CUTS.key, SEEK.key]
    state.draw_pile = ["BGStrike_G", "BGDefend_G"]
    powered = step(state, PlayCard(0))
    searching = step(powered, PlayCard(0))
    pending = step(searching, ChooseDrawPileCards((0,)))
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    chosen = step(pending, ChooseEnemyTarget(1))
    assert [member.hp for member in chosen.enemy_members] == [20, 15]


def test_a_thousand_cuts_draw_then_discard_waits_for_damage_row():
    draw_discard = CardDefinition("cuts_draw_discard", 0, (
        Effect(EffectType.DRAW_THEN_DISCARD_CHOICE, 1, Target.SELF),
    ))
    cards = {**CARDS, draw_discard.key: draw_discard}
    state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
    state.hand = [A_THOUSAND_CUTS.key, draw_discard.key]
    state.discard_pile = ["BGStrike_G"]
    powered = step(state, PlayCard(0))
    pending = step(powered, PlayCard(0))
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    assert (pending.hand, pending.pending_discard_count) == ([], 0)
    chosen = step(pending, ChooseEnemyTarget(0))
    assert (chosen.hand, chosen.pending_discard_count, chosen.enemy_hp) == (
        ["BGStrike_G"], 1, 15)
    assert legal_actions(chosen) == (DiscardCard(0),)


def test_a_thousand_cuts_resolves_before_void_on_draw_exhaust():
    state = new_game(deck=(), cards=CARDS, potions=(DRAW,),
                     enemy_hp=20, enemy_attack=0)
    state.hand = [A_THOUSAND_CUTS.key]
    state.discard_pile = ["BGVoidCard"]
    powered = step(state, PlayCard(0))
    pending = step(powered, UsePotion(0))
    assert (pending.hand, pending.energy) == ([], 1)
    chosen = step(pending, ChooseEnemyTarget(0))
    assert (chosen.enemy_hp, chosen.energy, chosen.hand) == (15, 0, [])
    assert "BGVoidCard" not in chosen.draw_pile + chosen.discard_pile + chosen.exhaust_pile


def test_a_thousand_cuts_registered_and_encodes_shuffle_power():
    assert CARDS[A_THOUSAND_CUTS.key] is A_THOUSAND_CUTS
    assert CARDS[A_THOUSAND_CUTS.upgrade.key] is A_THOUSAND_CUTS.upgrade
    for card, stacks in ((A_THOUSAND_CUTS, 5), (A_THOUSAND_CUTS.upgrade, 7)):
        assert card.kind == CardKind.POWER
        assert card.effects[0].amount == stacks
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_POWER
                   and token.amount == log1p(stacks) for token in tokens)
        assert any(token.trigger == Trigger.DRAW_PILE_SHUFFLED for token in tokens)
