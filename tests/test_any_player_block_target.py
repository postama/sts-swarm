from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           Target, new_game, step)


SELF = CardDefinition("self-block", 0, (
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
))
ANY = CardDefinition("any-player-block", 0, (
    Effect(EffectType.GAIN_BLOCK, 2, Target.ANY_PLAYER),
))


def test_any_player_block_resolves_to_player_in_single_player_combat():
    for card in (SELF, ANY):
        state = new_game(deck=(), cards={card.key: card},
                         enemy_hp=10, enemy_attack=0)
        state.hand = [card.key]
        state.player_dexterity = 1
        assert step(state, PlayCard(0)).block == 3


def test_any_player_target_remains_distinct_model_input():
    self_token = next(token for token in mechanic_tokens(SELF) if token.effect_type)
    any_token = next(token for token in mechanic_tokens(ANY) if token.effect_type)
    assert self_token.effect_type == any_token.effect_type == EffectType.GAIN_BLOCK
    assert self_token.target == Target.SELF
    assert any_token.target == Target.ANY_PLAYER
