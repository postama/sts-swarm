from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


def test_played_power_stays_active_and_out_of_deck_zones():
    power = CardDefinition("power", 0, (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),), power=True)
    state = new_game(deck=(power.key,), cards={power.key: power}, hand_size=1)
    played = step(state, PlayCard(0))
    assert played.active_powers == [power.key]
    assert (played.hand, played.draw_pile, played.discard_pile, played.exhaust_pile) == ([], [], [], [])
    later = step(played, EndTurn())
    assert later.active_powers == [power.key]
    assert state.active_powers == []
