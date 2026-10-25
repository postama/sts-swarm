import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, ChooseEnemyTarget, Effect,
                           EffectType, EnemyDefinition, PlayCard,
                           PotionDefinition, Target, Trigger, UsePotion,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import (CARDS, DAZED,
                                                    EVOLVE, FIRE_BREATHING, WRITHE)
from spire_rl.game.content.board_game.cards.fire_breathing import POWER
from spire_rl.game.definitions import CardTag, DamageKind


DRAW = PotionDefinition("draw-one", (Effect(EffectType.DRAW_CARDS, 1, Target.SELF),))


@pytest.mark.parametrize("card,damage", ((FIRE_BREATHING, 2),
                                         (FIRE_BREATHING.upgrade, 3)))
def test_fire_breathing_damages_on_status_and_curse_draws(card, damage):
    assert CARDS[card.key] is card
    assert card.kind == CardKind.POWER
    state = new_game(deck=(), cards=CARDS, potions=(DRAW, DRAW, DRAW),
                     enemy_hp=20, enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = ["BGStrike_R", WRITHE.key, DAZED.key]
    powered = step(state, PlayCard(0))
    assert powered.power_stacks[POWER.key] == damage
    assert powered.energy == state.energy - 1
    powered.enemy_block = 1
    powered.enemy_vulnerable = 1
    powered.player_strength = 3
    pending_status = step(powered, UsePotion(0))
    assert legal_actions(pending_status) == (ChooseEnemyTarget(0),)
    after_status = step(pending_status, ChooseEnemyTarget(0))
    assert after_status.enemy_hp == 20 - (damage - 1)
    assert after_status.enemy_block == 0
    assert after_status.enemy_vulnerable == 1
    pending_curse = step(after_status, UsePotion(0))
    assert legal_actions(pending_curse) == (ChooseEnemyTarget(0),)
    after_curse = step(pending_curse, ChooseEnemyTarget(0))
    assert after_curse.enemy_hp == after_status.enemy_hp - damage
    after_normal = step(after_curse, UsePotion(0))
    assert after_normal.enemy_hp == after_curse.enemy_hp


def test_fire_breathing_powers_stack_and_encode_both_drawn_kinds():
    state = new_game(deck=(), cards=CARDS, potions=(DRAW,),
                     enemy_hp=20, enemy_attack=0)
    state.hand = [FIRE_BREATHING.key, FIRE_BREATHING.upgrade.key]
    state.draw_pile = [DAZED.key]
    powered = step(step(state, PlayCard(0)), PlayCard(0))
    assert powered.power_stacks[POWER.key] == 5
    after = step(step(powered, UsePotion(0)), ChooseEnemyTarget(0))
    assert after.enemy_hp == 15
    for card, damage in ((FIRE_BREATHING, 2), (FIRE_BREATHING.upgrade, 3)):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_POWER
                   and token.amount == math.log1p(damage) for token in tokens)
        assert any(token.trigger == Trigger.CARD_DRAW for token in tokens)
        assert {token.card_kind for token in tokens if token.kind == 52} == {
            CardKind.CURSE}
        assert any(token.card_tag == CardTag.BOARD_GAME_STATUS for token in tokens)
        assert any(token.effect_type == EffectType.DEAL_DAMAGE
                   and token.damage_kind == DamageKind.THORNS
                   and token.target == Target.CHOSEN_ENEMY_ROW for token in tokens)


@pytest.mark.parametrize("curse_key", (
    "BGAscendersBane", "BGClumsy", "BGDecay", "BGDoubt", "BGInjury",
    "BGPain", "BGRegret", "BGShame", "BGWrithe",
))
def test_fire_breathing_recognizes_each_playable_curse(curse_key):
    assert CARDS[curse_key].kind == CardKind.CURSE
    state = new_game(deck=(), cards=CARDS, potions=(DRAW,),
                     enemy_hp=10, enemy_attack=0)
    state.hand = [FIRE_BREATHING.key]
    state.draw_pile = [curse_key]
    after = step(step(step(state, PlayCard(0)), UsePotion(0)), ChooseEnemyTarget(0))
    assert after.enemy_hp == 8


def test_fire_breathing_hits_only_the_chosen_row():
    enemies = tuple(EnemyDefinition(f"fire-{index}", 10, 0) for index in range(3))
    state = new_game(deck=(), cards=CARDS, potions=(DRAW,),
                     enemies=enemies, enemy_rows=(0, 1, 1))
    state.hand = [FIRE_BREATHING.key]
    state.draw_pile = [DAZED.key]
    pending = step(step(state, PlayCard(0)), UsePotion(0))
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    chosen = step(pending, ChooseEnemyTarget(1))
    assert [enemy.hp for enemy in chosen.enemy_members] == [10, 8, 8]


def test_fire_breathing_excludes_unmarked_status_cards():
    surrogate = CardDefinition("surrogate-status", 0, (), playable=False,
                               card_kind=CardKind.STATUS)
    cards = {**CARDS, surrogate.key: surrogate}
    state = new_game(deck=(), cards=cards, potions=(DRAW,), enemy_attack=0)
    state.hand = [FIRE_BREATHING.key]
    state.draw_pile = [surrogate.key]
    after = step(step(state, PlayCard(0)), UsePotion(0))
    assert after.enemy_hp == state.enemy_hp
    assert after.pending_enemy_target_effects == []


def test_fire_breathing_chooses_row_before_next_card_is_drawn():
    draw_two = PotionDefinition("draw-two", (Effect(EffectType.DRAW_CARDS, 2, Target.SELF),))
    state = new_game(deck=(), cards=CARDS, potions=(draw_two,), enemy_attack=0)
    state.hand = [FIRE_BREATHING.key]
    state.draw_pile = ["BGStrike_R", DAZED.key]
    pending = step(step(state, PlayCard(0)), UsePotion(0))
    assert pending.hand == [DAZED.key]
    assert pending.draw_pile == ["BGStrike_R"]
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    chosen = step(pending, ChooseEnemyTarget(0))
    assert chosen.hand == [DAZED.key, "BGStrike_R"]
    assert chosen.enemy_hp == state.enemy_hp - 2


def test_fire_breathing_row_choice_precedes_evolve_bonus_draw():
    state = new_game(deck=(), cards=CARDS, potions=(DRAW,), enemy_attack=0)
    state.hand = [FIRE_BREATHING.key, EVOLVE.key]
    state.draw_pile = ["BGStrike_R", DAZED.key]
    powered = step(step(state, PlayCard(0)), PlayCard(0))
    pending = step(powered, UsePotion(0))
    assert pending.hand == [DAZED.key]
    assert pending.draw_pile == ["BGStrike_R"]
    chosen = step(pending, ChooseEnemyTarget(0))
    assert chosen.hand == [DAZED.key, "BGStrike_R"]
    assert chosen.enemy_hp == state.enemy_hp - 2


@pytest.mark.parametrize("power_order", (
    (FIRE_BREATHING.key, EVOLVE.key),
    (EVOLVE.key, FIRE_BREATHING.key),
))
def test_fire_breathing_and_evolve_offer_a_row_for_each_chained_status(power_order):
    state = new_game(deck=(), cards=CARDS, potions=(DRAW,), enemy_attack=0)
    state.hand = list(power_order)
    state.draw_pile = ["BGStrike_R", DAZED.key, DAZED.key]
    powered = step(step(state, PlayCard(0)), PlayCard(0))
    first = step(powered, UsePotion(0))
    assert first.hand == [DAZED.key]
    assert legal_actions(first) == (ChooseEnemyTarget(0),)
    second = step(first, ChooseEnemyTarget(0))
    assert second.hand == [DAZED.key, DAZED.key]
    assert legal_actions(second) == (ChooseEnemyTarget(0),)
    done = step(second, ChooseEnemyTarget(0))
    assert done.hand == [DAZED.key, DAZED.key, "BGStrike_R"]
    assert done.enemy_hp == state.enemy_hp - 4
