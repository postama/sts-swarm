from spire_rl.game import EndTurn, new_game, step
from spire_rl.game.definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect


def test_first_turn_energy_gain_does_not_repeat_next_turn():
    relic = RelicDefinition(
        "test-energy",
        (TriggeredEffect(
            Trigger.FIRST_TURN_START, 1.0,
            (Effect(EffectType.GAIN_ENERGY, 1, Target.SELF),),
        ),),
    )
    first = new_game(relics=(relic,))
    assert first.energy == first.max_energy + 1
    second = step(first, EndTurn())
    assert second.energy == second.max_energy
