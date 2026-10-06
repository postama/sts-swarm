from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


def test_bonus_block_checks_top_discard_cost_when_effect_resolves():
    bonus = CardDefinition("bonus", 0, (Effect(EffectType.GAIN_BLOCK_IF_LAST_DISCARD_COST_ZERO, 2, Target.SELF),))
    free = CardDefinition("free", 0, ())
    costly = CardDefinition("costly", 1, ())
    cards = {card.key: card for card in (bonus, free, costly)}
    state = new_game(deck=(bonus.key,), cards=cards, hand_size=1)
    state.discard_pile = [costly.key, free.key]
    assert step(state, PlayCard(0)).block == 2
    state.discard_pile.reverse()
    assert step(state, PlayCard(0)).block == 0
