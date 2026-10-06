from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


def test_damage_bonus_counts_other_strike_cards_in_hand():
    payoff = CardDefinition("payoff", 0, (
        Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY, bonus_per_strike_in_hand=2),
    ), strike=True)
    strike = CardDefinition("strike", 0, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),), strike=True)
    skill = CardDefinition("skill", 0, ())
    cards = {card.key: card for card in (payoff, strike, skill)}
    state = new_game(deck=(payoff.key, strike.key, strike.key, skill.key),
                     cards=cards, hand_size=4)
    result = step(state, PlayCard(state.hand.index(payoff.key)))
    assert result.enemy_hp == 23


def test_strike_tag_and_bonus_are_encoded():
    strike = CardDefinition("strike", 0, (), strike=True)
    untagged = CardDefinition("plain", 0, ())
    assert mechanic_tokens(strike) != mechanic_tokens(untagged)
