from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


def test_hp_loss_bypasses_block_and_clamps_at_zero():
    card = CardDefinition("lose-hp", 0, (Effect(EffectType.LOSE_HP, 3, Target.SELF),))
    state = new_game(deck=(card.key,), cards={card.key: card},
                     player_hp=2, player_max_hp=5, hand_size=1)
    state.block = 9
    result = step(state, PlayCard(0))
    assert (result.player_hp, result.block) == (0, 9)
    assert state.player_hp == 2
