import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           RelicDefinition, Resource, Target, Trigger,
                           TriggeredEffect, new_game, step)


SHIELD = CardDefinition("hand-block-test", 0, (
    Effect(EffectType.GAIN_BLOCK_PER_CARD_IN_HAND, 1, Target.SELF),
))
FILLER = CardDefinition("hand-block-filler", 0, ())
RESPONSE = RelicDefinition("block-gain-response", (
    TriggeredEffect(Trigger.PLAYER_BLOCK_GAINED, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
    )),
))


@pytest.mark.parametrize(("other_cards", "expected_block", "expected_enemy_hp"), (
    (0, 0, 10), (1, 2, 9), (2, 4, 8),
))
def test_each_remaining_card_grants_block_and_fires_its_own_trigger(
        other_cards, expected_block, expected_enemy_hp):
    state = new_game(deck=(), cards={SHIELD.key: SHIELD, FILLER.key: FILLER},
                     relics=(RESPONSE,), enemy_hp=10, enemy_attack=0)
    state.hand = [SHIELD.key] + [FILLER.key] * other_cards
    state.player_dexterity = 1
    played = step(state, PlayCard(0))
    assert (played.block, played.enemy_hp) == (expected_block, expected_enemy_hp)


def test_hand_count_block_uses_typed_resource():
    assert any(token.effect_type == EffectType.GAIN_BLOCK_PER_CARD_IN_HAND
               and token.resource == Resource.HAND_CARDS
               for token in mechanic_tokens(SHIELD))
    with pytest.raises(ValueError, match="per-card Block"):
        Effect(EffectType.GAIN_BLOCK_PER_CARD_IN_HAND, 1, Target.ENEMY)
