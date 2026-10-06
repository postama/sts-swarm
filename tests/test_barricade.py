from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


def test_barricade_keeps_unused_block_between_turns():
    card = CardDefinition("barricade", 0, (Effect(EffectType.GAIN_BARRICADE, 0, Target.SELF),), power=True)
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1, enemy_attack=1)
    state.block = 5
    played = step(state, PlayCard(0))
    result = step(played, EndTurn())
    assert (result.player_barricade, result.block, result.player_hp) == (True, 4, 30)
    assert state.block == 5
