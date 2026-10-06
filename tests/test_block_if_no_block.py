from spire_rl.game import EndTurn, new_game, step
from spire_rl.game.definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect


def test_conditional_end_turn_block_checks_after_metallicize():
    relic = RelicDefinition("guard", (TriggeredEffect(
        Trigger.END_TURN, 1.0,
        (Effect(EffectType.GAIN_BLOCK_IF_NO_BLOCK, 1, Target.SELF),),
    ),))
    state = new_game(relics=(relic,), enemy_attack=2)
    guarded = step(state, EndTurn())
    assert guarded.player_hp == 29
    state.player_metallicize = 1
    metallicized = step(state, EndTurn())
    assert metallicized.player_hp == 29


def test_conditional_block_does_not_add_when_block_already_present():
    relic = RelicDefinition("guard", (TriggeredEffect(
        Trigger.END_TURN, 1.0,
        (Effect(EffectType.GAIN_BLOCK_IF_NO_BLOCK, 1, Target.SELF),),
    ),))
    state = new_game(relics=(relic,), enemy_attack=2)
    state.block = 1
    state.player_barricade = True
    assert step(state, EndTurn()).player_hp == 29
