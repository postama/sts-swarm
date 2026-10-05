from collections import Counter

import pytest

from spire_rl.game import (
    CARDS, LUCKY_SHIELD, CardDefinition, Effect, EffectType, EnemyDefinition, EndTurn,
    IllegalAction, PlayCard, RelicDefinition, Target, Trigger, TriggeredEffect,
    legal_actions, new_game, step,
)


def _single(key: str, **kwargs):
    return new_game(deck=(key,), hand_size=1, **kwargs)


def test_strike_damage_energy_and_input_immutability():
    state = _single("strike", seed=3)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy, result.hand, result.discard_pile) == (24, 2, [], ["strike"])
    assert (state.enemy_hp, state.energy, state.hand) == (30, 3, ["strike"])


def test_defend_block_absorbs_attack_and_resets_next_turn():
    state = _single("defend", enemy_attack=7)
    blocked = step(state, PlayCard(0))
    assert blocked.block == 5
    next_turn = step(blocked, EndTurn())
    assert (next_turn.player_hp, next_turn.block, next_turn.energy, next_turn.turn) == (28, 0, 3, 2)
    assert next_turn.hand == ["defend"]


def test_heavy_strike_cost_and_kill():
    state = _single("heavy_strike", enemy_hp=14)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy, result.winner) == (0, 1, "player")
    assert legal_actions(result) == ()
    with pytest.raises(IllegalAction):
        step(result, EndTurn())


def test_legal_actions_reject_unaffordable_missing_and_negative_indices():
    state = _single("heavy_strike", max_energy=1)
    assert legal_actions(state) == (EndTurn(),)
    for action in (PlayCard(0), PlayCard(-1), PlayCard(1)):
        with pytest.raises(IllegalAction):
            step(state, action)


def test_enemy_win_and_no_extra_turn():
    state = _single("strike", player_hp=4, enemy_attack=7)
    result = step(state, EndTurn())
    assert (result.player_hp, result.winner, result.turn) == (0, "enemy", 1)


def test_multiple_effects_use_generic_resolution():
    hybrid = CardDefinition("hybrid", 1, (
        Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY),
        Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
    ))
    state = _single("hybrid", cards={"hybrid": hybrid})
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.block) == (26, 2)


def test_relic_trigger_at_initial_and_subsequent_turns():
    certain = RelicDefinition("certain", (
        TriggeredEffect(Trigger.TURN_START, 1.0,
                        (Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),)),
    ))
    state = _single("strike", relics=(certain,), enemy_attack=1)
    assert state.block == 3
    next_turn = step(state, EndTurn())
    assert (next_turn.player_hp, next_turn.block, next_turn.turn) == (30, 3, 2)


def test_seeded_relic_trigger_is_repeatable_and_clone_independent():
    a = _single("strike", seed=18, relics=(LUCKY_SHIELD,))
    b = _single("strike", seed=18, relics=(LUCKY_SHIELD,))
    assert a == b
    clone = a.clone()
    clone.hand.clear()
    clone.rng.random()
    assert a.hand == ["strike"]
    assert a.rng.state != clone.rng.state
    for _ in range(4):
        a, b = step(a, EndTurn()), step(b, EndTurn())
        assert a == b


def test_trigger_frequency_is_consistent_with_one_sixth():
    trials = 6000
    hits = sum(_single("strike", seed=i, relics=(LUCKY_SHIELD,)).block == 3
               for i in range(trials))
    assert 0.14 < hits / trials < 0.19


def test_cards_recycle_without_duplication():
    state = new_game(seed=9, hand_size=3)
    expected = Counter(state.hand + state.draw_pile + state.discard_pile)
    for _ in range(5):
        state = step(state, EndTurn())
        assert Counter(state.hand + state.draw_pile + state.discard_pile) == expected


def test_invalid_definitions_and_deck():
    with pytest.raises(ValueError):
        Effect(EffectType.GAIN_BLOCK, -1, Target.SELF)
    with pytest.raises(ValueError):
        TriggeredEffect(Trigger.TURN_START, 1.1, ())
    with pytest.raises(ValueError):
        new_game(deck=("unknown",))


def test_generic_combat_start_heal_and_enemy_definition():
    healing = RelicDefinition("healing", (
        TriggeredEffect(Trigger.COMBAT_START, 1.0,
                        (Effect(EffectType.HEAL, 2, Target.SELF),)),
    ))
    enemy = EnemyDefinition("test_enemy", hp=4, attack=1)
    state = new_game(deck=("strike",), hand_size=1, relics=(healing,),
                     player_hp=3, player_max_hp=5, enemy=enemy)
    assert (state.player_hp, state.enemy_hp, state.enemy_attack) == (5, 4, 1)
    assert state.clone().enemy_definition == enemy
    with pytest.raises(ValueError):
        EnemyDefinition("invalid", hp=0, attack=1)
