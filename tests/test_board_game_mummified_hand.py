from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Resource, Target, Trigger, UseRelic,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.relics import MUMMIFIED_HAND, RELICS


POWER = CardDefinition("mummified-hand-power", 0, (
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
), power=True)


def test_mummified_hand_gains_two_energy_once_after_power_play():
    state = new_game(deck=(), cards={POWER.key: POWER},
                     relics=(MUMMIFIED_HAND,), enemy_attack=0)
    state.hand = [POWER.key]
    assert UseRelic(0) not in legal_actions(state)
    powered = step(state, PlayCard(0))
    assert UseRelic(0) in legal_actions(powered)
    used = step(powered, UseRelic(0))
    assert (used.energy, used.relic_uses) == (5, [1])
    assert UseRelic(0) not in legal_actions(used)


def test_mummified_hand_encodes_power_play_condition():
    assert RELICS[MUMMIFIED_HAND.key] is MUMMIFIED_HAND
    tokens = mechanic_tokens(MUMMIFIED_HAND)
    assert any(t.kind == 69 and t.trigger == Trigger.POWER_CARD_PLAYED and
               t.resource == Resource.POWERS_PLAYED_THIS_TURN for t in tokens)
    assert any(t.effect_type == EffectType.GAIN_ENERGY and t.amount > 0
               for t in tokens)


def test_mummified_hand_requires_a_power_in_the_current_turn():
    state = new_game(deck=(), cards={POWER.key: POWER},
                     relics=(MUMMIFIED_HAND,), enemy_attack=0)
    state.hand = [POWER.key]
    powered = step(state, PlayCard(0))
    assert UseRelic(0) in legal_actions(powered)
    next_turn = step(powered, EndTurn())
    assert UseRelic(0) not in legal_actions(next_turn)
    next_turn.hand = [POWER.key]
    powered_again = step(next_turn, PlayCard(0))
    assert UseRelic(0) in legal_actions(powered_again)
    used = step(powered_again, UseRelic(0))
    assert used.energy == powered_again.energy + 2
    assert UseRelic(0) not in legal_actions(used)
