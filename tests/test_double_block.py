from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


def test_double_block_uses_current_block():
    card = CardDefinition("double", 0, (Effect(EffectType.DOUBLE_BLOCK, 0, Target.SELF),))
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1)
    state.block = 3
    result = step(state, PlayCard(0))
    assert (result.block, state.block) == (6, 3)
