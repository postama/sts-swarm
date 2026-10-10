import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, Effect, EffectType, PlayCard,
                           PotionDefinition, Target, Trigger, UsePotion,
                           new_game, step)
from spire_rl.game.content.board_game.cards import (CARDS, DAZED,
                                                    FIRE_BREATHING, WRITHE)
from spire_rl.game.content.board_game.cards.fire_breathing import POWER
from spire_rl.game.definitions import DamageKind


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
    after_status = step(powered, UsePotion(0))
    assert after_status.enemy_hp == 20 - (damage - 1)
    assert after_status.enemy_block == 0
    assert after_status.enemy_vulnerable == 1
    after_curse = step(after_status, UsePotion(0))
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
    after = step(powered, UsePotion(0))
    assert after.enemy_hp == 15
    for card, damage in ((FIRE_BREATHING, 2), (FIRE_BREATHING.upgrade, 3)):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_POWER
                   and token.amount == math.log1p(damage) for token in tokens)
        assert any(token.trigger == Trigger.CARD_DRAW for token in tokens)
        assert {token.card_kind for token in tokens if token.kind == 52} == {
            CardKind.STATUS, CardKind.CURSE}
        assert any(token.effect_type == EffectType.DEAL_DAMAGE
                   and token.damage_kind == DamageKind.THORNS for token in tokens)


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
    after = step(step(state, PlayCard(0)), UsePotion(0))
    assert after.enemy_hp == 8
