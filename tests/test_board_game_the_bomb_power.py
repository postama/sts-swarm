import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           PlayCard, Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.powers import POWERS
from spire_rl.game.content.board_game.powers.the_bomb import POWER, UPGRADED_POWER


@pytest.mark.parametrize("power,damage", ((POWER, 10), (UPGRADED_POWER, 12)))
def test_bomb_power_delays_damage_then_exhausts_its_source(power, damage):
    card = CardDefinition(f"bomb_fixture_{damage}", 0, (
        Effect(EffectType.APPLY_TIMED_POWER, 3, Target.SELF, power=power),
    ), power=True)
    state = new_game(deck=(), cards={card.key: card}, enemy_hp=30,
                     enemy_attack=0)
    state.hand = [card.key]
    state = step(state, PlayCard(0))
    for remaining in (2, 1):
        state = step(state, EndTurn())
        assert state.timed_power_instances[0][1] == remaining
        assert state.enemy_hp == 30
    state.enemy_block = 4
    state = step(state, EndTurn())
    assert state.enemy_hp == 30 - (damage - 4)
    assert state.timed_power_instances == []
    assert state.exhaust_pile == [card.key]
    assert state.powers_played_this_combat == 0


def test_bomb_power_model_tokens_encode_timing_and_damage():
    for power, damage in ((POWER, 10), (UPGRADED_POWER, 12)):
        assert POWERS[power.key] is power
        tokens = mechanic_tokens(power)
        assert any(token.kind == 111 and token.trigger == Trigger.END_TURN_BEFORE_CARDS
                   for token in tokens)
        assert any(token.effect_type == EffectType.DEAL_DAMAGE
                   and token.target == Target.ALL_ENEMIES
                   and token.amount > 0 for token in tokens)
        assert power.triggered_effects[0].effects[0].amount == damage


def test_two_bombs_keep_independent_countdowns_and_exhaust_both_sources():
    card = CardDefinition("two-bomb-fixture", 0, (
        Effect(EffectType.APPLY_TIMED_POWER, 3, Target.SELF, power=POWER),
    ), power=True)
    state = new_game(deck=(), cards={card.key: card}, enemy_hp=30,
                     enemy_attack=0)
    state.hand = [card.key, card.key]
    state = step(step(state, PlayCard(0)), PlayCard(0))
    assert len(state.timed_power_instances) == 2
    for _ in range(3):
        state = step(state, EndTurn())
    assert state.enemy_hp == 10
    assert state.timed_power_instances == []
    assert state.active_powers == []
    assert state.exhaust_pile == [card.key, card.key]
    assert state.powers_played_this_combat == 0
