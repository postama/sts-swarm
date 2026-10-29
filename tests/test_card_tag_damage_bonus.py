import pytest
import torch

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import PERFECTED_STRIKE, STRIKE_RED
from spire_rl.game.definitions import CardDefinition, CardTag, Effect, EffectType, RelicDefinition, Resource, Target


def test_tagged_damage_bonus_applies_only_to_matching_attacks():
    tagged = CardDefinition("tagged", 0, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),),
                            tags=(CardTag.STARTER_STRIKE,))
    untagged = CardDefinition("untagged", 0, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),))
    bonus = RelicDefinition("bonus", (), (
        Effect(EffectType.GAIN_CARD_DAMAGE_BONUS, 1, Target.SELF,
               required_card_tag=CardTag.STARTER_STRIKE),
    ))
    cards = {card.key: card for card in (tagged, untagged)}
    state = new_game(deck=tuple(cards), cards=cards, relics=(bonus,), hand_size=2,
                     enemy_hp=20)
    assert state.card_damage_bonuses == {CardTag.STARTER_STRIKE: 1}
    after_tagged = step(state, PlayCard(state.hand.index(tagged.key)))
    after_untagged = step(after_tagged, PlayCard(after_tagged.hand.index(untagged.key)))
    assert after_tagged.enemy_hp == 18
    assert after_untagged.enemy_hp == 17
    assert state.enemy_hp == 20
    assert after_tagged.card_damage_bonuses is not state.card_damage_bonuses


def test_starter_strike_tag_is_distinct_from_general_strike_tag():
    assert CardTag.STARTER_STRIKE in STRIKE_RED.tags
    assert CardTag.STARTER_STRIKE in STRIKE_RED.upgraded().tags
    assert CardTag.STARTER_STRIKE not in PERFECTED_STRIKE.tags
    assert STRIKE_RED.strike and PERFECTED_STRIKE.strike


def test_tagged_bonus_is_represented_in_shared_mechanic_tokens():
    tagged = CardDefinition("tagged", 0, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),),
                            tags=(CardTag.STARTER_STRIKE,))
    bonus = RelicDefinition("bonus", (), (
        Effect(EffectType.GAIN_CARD_DAMAGE_BONUS, 1, Target.SELF,
               required_card_tag=CardTag.STARTER_STRIKE),
    ))
    assert any(token.card_tag == CardTag.STARTER_STRIKE for token in mechanic_tokens(tagged))
    assert any(token.card_tag == CardTag.STARTER_STRIKE
               and token.effect_type == EffectType.GAIN_CARD_DAMAGE_BONUS
               and token.resource == Resource.OUTGOING_NORMAL_DAMAGE
               for token in mechanic_tokens(bonus))
    model = SemanticEntityEncoder(embedding_dim=16, layers=1)
    assert torch.isfinite(model([tagged, bonus])).all()


def test_tagged_damage_bonus_requires_tag():
    with pytest.raises(ValueError):
        Effect(EffectType.GAIN_CARD_DAMAGE_BONUS, 1, Target.SELF)
