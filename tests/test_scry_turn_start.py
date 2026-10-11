from spire_rl.game import (CardDefinition, ChooseScryDiscards, Effect,
                           EffectType, EndTurn, PlayCard, PowerDefinition,
                           Target, Trigger, TriggeredEffect, new_game, step)


SCRY_POWER = PowerDefinition("test_start_turn_scry", (), (
    TriggeredEffect(Trigger.TURN_START, 1.0, (
        Effect(EffectType.SCRY, 2, Target.SELF),
    ), scale_with_power_stacks=True),
))
GRANT = CardDefinition("test_start_turn_scry_grant", 0, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=SCRY_POWER),
), power=True)
FILLERS = tuple(CardDefinition(f"test_start_turn_filler_{i}", 0, ()) for i in range(3))
CARDS = {card.key: card for card in (GRANT, *FILLERS)}


def test_turn_start_scry_finishes_before_normal_draw():
    state = new_game(deck=(), cards=CARDS, hand_size=1, enemy_attack=0)
    state.hand = [GRANT.key]
    state.draw_pile = [card.key for card in FILLERS]
    powered = step(state, PlayCard(0))
    pending = step(powered, EndTurn())
    assert pending.turn == 2
    assert pending.hand == []
    assert pending.pending_turn_start_after_scry
    assert pending.pending_scry_cards == (FILLERS[2].key, FILLERS[1].key)
    resolved = step(pending, ChooseScryDiscards((0,)))
    assert resolved.hand == [FILLERS[1].key]
    assert resolved.draw_pile == [FILLERS[0].key]
    assert resolved.discard_pile[-1] == FILLERS[2].key
    assert not resolved.pending_turn_start_after_scry
