from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


def test_metallicize_stacks_and_blocks_before_enemy_attacks():
    card = CardDefinition("metal", 0, (Effect(EffectType.GAIN_METALLICIZE, 2, Target.SELF),), power=True)
    state = new_game(deck=(card.key, card.key), cards={card.key: card}, hand_size=2,
                     player_hp=10, enemy_attack=3)
    first = step(state, PlayCard(0))
    first = step(first, PlayCard(0))
    assert first.player_metallicize == 4
    next_turn = step(first, EndTurn())
    assert (next_turn.player_hp, next_turn.player_metallicize) == (10, 4)
    assert next_turn.active_powers == [card.key, card.key]
