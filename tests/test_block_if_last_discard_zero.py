from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import PlayCard, Resource, new_game, step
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


def test_bonus_block_uses_printed_cost_despite_active_discount():
    bonus = CardDefinition("bonus-discount-test", 0, (
        Effect(EffectType.GAIN_BLOCK_IF_LAST_DISCARD_COST_ZERO, 2, Target.SELF),))
    discounted = CardDefinition("discounted", 1, (),
                                cost_reduction_per_power_in_play=1)
    state = new_game(deck=(), cards={bonus.key: bonus, discounted.key: discounted},
                     enemy_attack=0)
    state.hand = [bonus.key]
    state.discard_pile = [discounted.key]
    state.active_powers = ["active-power"]

    result = step(state, PlayCard(0))

    assert result.block == 0
    assert any(token.resource == Resource.PRINTED_CARD_COST
               for token in mechanic_tokens(bonus))
