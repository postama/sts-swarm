"""Die-gated relics choose a hand card and refresh their use each turn."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CopyDieAbility, Effect, EffectType,
                           EndTurn, RelicDefinition, Resource, Target, UseRelic,
                           legal_actions, new_game, step)
from spire_rl.game.definitions import DamageKind


A = CardDefinition("die_relic_a", 0, ())
B = CardDefinition("die_relic_b", 0, ())
CARDS = {card.key: card for card in (A, B)}
EFFECTS = (
    Effect(EffectType.EXHAUST_CHOSEN_CARDS, 1, Target.SELF,
           min_chosen_cards=1),
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY,
           damage_kind=DamageKind.THORNS),
)
RELIC = RelicDefinition("die_relic", (), active_effects=EFFECTS,
                        active_uses_per_turn=1, active_die_rolls=(1, 2),
                        die_ability_effects=EFFECTS)


def _state():
    state = new_game(deck=(), cards=CARDS, relics=(RELIC,), enemy_hp=20,
                     enemy_attack=0)
    state.hand = [A.key, B.key]
    state.enemy_roll = 1
    state.die_roll_locked = True
    return state


def test_die_gated_relic_requests_a_real_roll_at_turn_start():
    state = new_game(deck=(), cards=CARDS, relics=(RELIC,), enemy_attack=0)
    assert state.die_roll_locked
    assert 1 <= state.enemy_roll <= 6


def test_die_relic_requires_roll_and_hand_then_refreshes_next_turn():
    state = _state()
    assert UseRelic(0, (0,)) in legal_actions(state)
    assert UseRelic(0, (1,)) in legal_actions(state)
    state.enemy_roll = 3
    assert not any(isinstance(action, UseRelic) for action in legal_actions(state))
    state.enemy_roll = 2
    used = step(state, UseRelic(0, (1,)))
    assert used.enemy_hp == 18
    assert used.exhaust_pile == [B.key]
    assert used.hand == [A.key]
    assert used.relic_uses_this_turn == [1]
    assert not any(isinstance(action, UseRelic) for action in legal_actions(used))
    next_turn = step(used, EndTurn())
    assert next_turn.relic_uses_this_turn == [0]
    next_turn.enemy_roll = 1
    assert UseRelic(0, (0,)) in legal_actions(next_turn)


def test_copied_die_ability_can_choose_which_card_to_exhaust():
    state = _state()
    state.die_copy_any = True
    choices = legal_actions(state)
    assert CopyDieAbility(0, 0, (0,)) in choices
    assert CopyDieAbility(0, 0, (1,)) in choices
    copied = step(state, CopyDieAbility(0, 0, (0,)))
    assert copied.exhaust_pile == [A.key]
    assert copied.enemy_hp == 18
    assert not copied.die_copy_any


def test_die_roll_and_per_turn_use_are_encoded():
    tokens = mechanic_tokens(RELIC)
    assert any(token.kind == 103 for token in tokens)
    assert sum(token.kind == 104 and token.resource == Resource.DIE_ROLL
               for token in tokens) == 2
