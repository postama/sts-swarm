import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, Effect, EffectType, EndTurn, PlayCard,
                           Resource, Target, new_game, step)
from spire_rl.game.content.board_game.cards import BUFFER, CARDS
from spire_rl.game.content.board_game.powers import BUFFER as BUFFER_POWER
from spire_rl.game.engine import _resolve


@pytest.mark.parametrize("card,charges", ((BUFFER, 1), (BUFFER.upgrade, 2)))
def test_buffer_prevents_enemy_hits_then_exhausts_source_card(card, charges):
    state = new_game(deck=(), cards=CARDS, enemy_attack=3)
    state.hand = [card.key]
    powered = step(state, PlayCard(0))
    assert powered.energy == state.energy - 2
    assert powered.power_stacks[BUFFER_POWER.key] == charges
    assert powered.active_powers == [card.key]
    for remaining in range(charges - 1, -1, -1):
        powered = step(powered, EndTurn())
        assert powered.player_hp == state.player_hp
        assert powered.power_stacks.get(BUFFER_POWER.key, 0) == remaining
    assert powered.active_powers == []
    assert powered.exhaust_pile == [card.key]
    hit_after_expiry = step(powered, EndTurn())
    assert hit_after_expiry.player_hp == state.player_hp - 3


def test_buffer_registered_and_encodes_prevention_and_exhaustion():
    assert CARDS[BUFFER.key] is BUFFER
    assert CARDS[BUFFER.upgrade.key] is BUFFER.upgrade
    for card, charges in ((BUFFER, 1), (BUFFER.upgrade, 2)):
        assert card.kind == CardKind.POWER
        assert card.effects[0].amount == charges
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_POWER for token in tokens)
        assert any(token.kind == 43 and token.resource == Resource.PLAYER_HP
                   for token in tokens)
        assert any(token.kind == 44 and token.resource == Resource.EXHAUST_PILE_CARDS
                   for token in tokens)


def test_buffer_card_ignores_blocked_hit_then_prevents_direct_hp_loss():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [BUFFER.key]
    powered = step(state, PlayCard(0))
    powered.block = 2
    _resolve(powered, Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER), attack=True)
    assert powered.block == 0
    assert powered.power_stacks[BUFFER_POWER.key] == 1
    assert powered.active_powers == [BUFFER.key]

    _resolve(powered, Effect(EffectType.LOSE_HP, 2, Target.SELF))
    assert powered.player_hp == state.player_hp
    assert BUFFER_POWER.key not in powered.power_stacks
    assert powered.active_powers == []
    assert powered.exhaust_pile == [BUFFER.key]
