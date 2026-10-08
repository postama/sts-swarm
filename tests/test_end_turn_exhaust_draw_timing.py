from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           PowerDefinition, Target, Trigger, TriggeredEffect,
                           new_game, step)


ETHEREAL = CardDefinition("end-turn-ethereal", 0, (), ethereal=True, playable=False)
NORMAL = CardDefinition("end-turn-normal", 0, ())
DRAWN = CardDefinition("exhaust-drawn", 0, ())
SPARE = CardDefinition("next-turn-drawn", 0, ())
POWER = PowerDefinition("exhaust-draw", (), (
    TriggeredEffect(Trigger.CARD_EXHAUST, 1.0, (
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
    )),
))


def test_ethereal_exhaust_draw_resolves_after_end_turn_discard():
    cards = {card.key: card for card in (ETHEREAL, NORMAL, DRAWN, SPARE)}
    state = new_game(deck=tuple(cards), cards=cards, hand_size=1,
                     enemy_attack=0)
    state.hand = [ETHEREAL.key, NORMAL.key]
    state.draw_pile = [SPARE.key, DRAWN.key]
    state.discard_pile = []
    state.player_power_definitions[POWER.key] = POWER
    state.power_stacks[POWER.key] = 1
    result = step(state, EndTurn())
    assert ETHEREAL.key in result.exhaust_pile
    assert NORMAL.key in result.discard_pile
    assert DRAWN.key in result.hand
