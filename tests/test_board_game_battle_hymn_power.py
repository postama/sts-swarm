import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Stance, Target, Trigger, UsePower, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.powers import BATTLE_HYMN, POWERS


_GRANT = CardDefinition("test_battle_hymn_grant", 0, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=BATTLE_HYMN),
), power=True)


@pytest.mark.parametrize(("stance", "damage"), (
    (Stance.NEUTRAL, 2), (Stance.CALM, 2), (Stance.WRATH, 4),
))
def test_battle_hymn_click_deals_thorns_damage_once_per_turn(stance, damage):
    state = new_game(deck=(), cards={_GRANT.key: _GRANT}, enemy_hp=20, enemy_attack=0)
    state.hand = [_GRANT.key]
    state.stance = stance
    powered = step(state, PlayCard(0))
    assert POWERS[BATTLE_HYMN.key] is BATTLE_HYMN
    assert UsePower(BATTLE_HYMN.key) in legal_actions(powered)
    used = step(powered, UsePower(BATTLE_HYMN.key))
    assert used.enemy_hp == 20 - damage
    assert UsePower(BATTLE_HYMN.key) not in legal_actions(used)
    ended = step(used, EndTurn())
    assert ended.enemy_hp == 20 - damage


def test_battle_hymn_activates_at_turn_end_if_unused():
    state = new_game(deck=(), cards={_GRANT.key: _GRANT}, enemy_hp=20, enemy_attack=0)
    state.hand = [_GRANT.key]
    powered = step(state, PlayCard(0))
    ended = step(powered, EndTurn())
    assert ended.enemy_hp == 18
    assert UsePower(BATTLE_HYMN.key) in legal_actions(ended)


def test_battle_hymn_encoder_exposes_activation_stance_and_damage():
    tokens = mechanic_tokens(BATTLE_HYMN)
    assert any(token.trigger == Trigger.POWER_ACTIVATE for token in tokens)
    assert any(token.trigger == Trigger.END_TURN for token in tokens)
    assert any(token.kind == 72 and token.stance == Stance.WRATH for token in tokens)
    assert any(token.kind == 76 and token.stance == Stance.WRATH for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.amount == pytest.approx(math.log1p(2)) for token in tokens)
