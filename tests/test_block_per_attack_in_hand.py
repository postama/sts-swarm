import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.definitions import (CardDefinition, Effect, EffectType,
                                      PowerDefinition, Resource, Target, Trigger,
                                      TriggeredEffect)


def test_block_per_attack_counts_remaining_attack_cards():
    rage = CardDefinition("rage", 0, (Effect(EffectType.GAIN_BLOCK_PER_ATTACK_IN_HAND, 2, Target.SELF),))
    attack = CardDefinition("attack", 0, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),))
    skill = CardDefinition("skill", 0, ())
    cards = {card.key: card for card in (rage, attack, skill)}
    state = new_game(deck=(rage.key, attack.key, attack.key, skill.key), cards=cards, hand_size=4)
    result = step(state, PlayCard(state.hand.index(rage.key)))
    assert result.block == 4


def test_block_per_attack_emits_one_gain_event_per_attack_in_hand():
    response = PowerDefinition("block-gain-response", (), (
        TriggeredEffect(Trigger.PLAYER_BLOCK_GAINED, 1.0, (
            Effect(EffectType.GAIN_ENERGY, 1, Target.SELF),
        )),
    ))
    grant = CardDefinition("grant-block-response", 0, (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=response),
    ))
    rage = CardDefinition("rage", 0, (
        Effect(EffectType.GAIN_BLOCK_PER_ATTACK_IN_HAND, 2, Target.SELF),
    ))
    attack = CardDefinition("attack", 0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
    ))
    cards = {card.key: card for card in (grant, rage, attack)}
    state = new_game(deck=(), cards=cards)
    state.hand = [grant.key, rage.key, attack.key, attack.key]
    result = step(step(state, PlayCard(0)), PlayCard(0))
    assert (result.block, result.energy) == (4, 5)
    assert any(token.kind == 5
               and token.effect_type == EffectType.GAIN_BLOCK_PER_ATTACK_IN_HAND
               and token.resource == Resource.HAND_ATTACK_CARDS
               and token.amount == math.log1p(2)
               for token in mechanic_tokens(rage))
