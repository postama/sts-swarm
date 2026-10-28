from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           Resource, Target, new_game, step)


def test_any_player_strength_resolves_to_only_player_and_preserves_target_input():
    card = CardDefinition("any-player-strength", 0, (
        Effect(EffectType.GAIN_STRENGTH, 2, Target.ANY_PLAYER),
    ))
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.player_strength == 2
    assert any(token.kind == 5
               and token.effect_type == EffectType.GAIN_STRENGTH
               and token.target == Target.ANY_PLAYER
               and token.resource == Resource.PLAYER_STRENGTH
               for token in mechanic_tokens(card))
