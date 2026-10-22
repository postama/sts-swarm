import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EndTurn, PlayCard,
                           UsePower, new_game, step)
from spire_rl.game.content.board_game.cards import BATTLE_HYMN, CARDS
from spire_rl.game.content.board_game.powers import BATTLE_HYMN as BATTLE_HYMN_POWER


@pytest.mark.parametrize(("card", "stacks"), (
    (BATTLE_HYMN, 1), (BATTLE_HYMN.upgraded(), 2),
))
def test_battle_hymn_card_applies_clickable_power(card, stacks):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key]
    played = step(state, PlayCard(0))
    assert (played.energy, played.power_stacks[BATTLE_HYMN_POWER.key]) == (2, stacks)
    assert card.effects[0].power is BATTLE_HYMN_POWER
    used = step(played, UsePower(BATTLE_HYMN_POWER.key))
    used = step(used, ChooseEnemyTarget(0))
    assert used.enemy_hp == 20 - stacks
    ended = step(used, EndTurn())
    assert ended.enemy_hp == 20 - stacks
    assert CARDS[card.key] is card
    assert any(token.effect_type == EffectType.APPLY_POWER
               and token.amount == pytest.approx(math.log1p(stacks))
               for token in mechanic_tokens(card))
