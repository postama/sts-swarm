from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


def test_block_per_attack_counts_remaining_attack_cards():
    rage = CardDefinition("rage", 0, (Effect(EffectType.GAIN_BLOCK_PER_ATTACK_IN_HAND, 2, Target.SELF),))
    attack = CardDefinition("attack", 0, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),))
    skill = CardDefinition("skill", 0, ())
    cards = {card.key: card for card in (rage, attack, skill)}
    state = new_game(deck=(rage.key, attack.key, attack.key, skill.key), cards=cards, hand_size=4)
    result = step(state, PlayCard(state.hand.index(rage.key)))
    assert result.block == 4
