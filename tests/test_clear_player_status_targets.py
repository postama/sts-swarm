from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard, Target,
                           new_game, step)


def test_clear_status_effects_preserve_printed_player_targets_in_solo_combat():
    card = CardDefinition("clear-status", 0, (
        Effect(EffectType.CLEAR_WEAK, 0, Target.ANY_PLAYER),
        Effect(EffectType.CLEAR_VULNERABLE, 0, Target.ALL_PLAYERS),
    ))
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1)
    state.player_weak = 2
    state.player_vulnerable = 3
    played = step(state, PlayCard(0))
    assert played.player_weak == 0
    assert played.player_vulnerable == 0
    assert [(token.effect_type, token.target) for token in mechanic_tokens(card)
            if token.effect_type] == [
                (EffectType.CLEAR_WEAK, Target.ANY_PLAYER),
                (EffectType.CLEAR_VULNERABLE, Target.ALL_PLAYERS),
            ]
