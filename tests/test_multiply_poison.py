from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


def test_multiply_poison_requires_existing_stacks_and_caps_at_thirty():
    card = CardDefinition("multiply", 0, (Effect(EffectType.MULTIPLY_POISON, 3, Target.ENEMY),))
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1)
    assert step(state, PlayCard(0)).enemy_poison == 0
    state.enemy_poison = 11
    result = step(state, PlayCard(0))
    assert (result.enemy_poison, state.enemy_poison) == (30, 11)
