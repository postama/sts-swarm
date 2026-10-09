from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, Resource, new_game, step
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


def test_energy_effects_encode_shared_resource():
    for effect_type in (EffectType.GAIN_ENERGY, EffectType.MULTIPLY_ENERGY,
                        EffectType.GAIN_ENERGY_PER_TURN):
        relic = RelicDefinition(
            "energy-encoding",
            (TriggeredEffect(Trigger.FIRST_TURN_START, 1.0,
                             (Effect(effect_type, 2, Target.SELF),)),),
        )
        tokens = mechanic_tokens(relic)
        assert any(token.effect_type == effect_type and
                   token.resource == Resource.ENERGY for token in tokens)
