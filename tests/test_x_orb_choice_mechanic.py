from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, legal_actions, new_game, step
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING


X_EVOKE = CardDefinition("x-evoke", -1, (
    Effect(EffectType.EVOKE_ORB, 0, Target.CHOSEN_ORB,
           x_amount_per_energy=1),))


def test_zero_x_evokes_nothing_and_needs_no_orb_choice():
    state = new_game(deck=(X_EVOKE.key,), cards={X_EVOKE.key: X_EVOKE}, hand_size=1)
    state.orbs = [LIGHTNING, FROST]
    actions = legal_actions(state)
    assert PlayCard(0, x_energy=0) in actions
    assert PlayCard(0, 0, 0) not in actions
    assert PlayCard(0, 0, 2) in actions
    assert PlayCard(0, 1, 2) in actions
    zero = step(state, PlayCard(0, x_energy=0))
    assert (zero.energy, zero.orbs) == (3, [LIGHTNING, FROST])


def test_positive_x_evokes_one_selected_orb_repeatedly():
    state = new_game(deck=(X_EVOKE.key,), cards={X_EVOKE.key: X_EVOKE}, hand_size=1)
    state.orbs = [LIGHTNING, FROST]
    after = step(state, PlayCard(0, 0, 2))
    assert (after.enemy_hp, after.orbs, after.energy) == (26, [FROST], 1)
    assert state.orbs == [LIGHTNING, FROST]
