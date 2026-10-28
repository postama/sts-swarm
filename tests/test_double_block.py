from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.definitions import (CardDefinition, Effect, EffectType,
                                      Resource, Target)


def test_double_block_uses_current_block():
    card = CardDefinition("double", 0, (Effect(EffectType.DOUBLE_BLOCK, 0, Target.SELF),))
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1)
    state.block = 3
    result = step(state, PlayCard(0))
    assert (result.block, state.block) == (6, 3)


def test_double_block_links_to_current_block_without_card_dexterity():
    card = CardDefinition("double", 0, (
        Effect(EffectType.DOUBLE_BLOCK, 0, Target.SELF),
    ))
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1)
    state.block = 3
    state.player_dexterity = 2
    result = step(state, PlayCard(0))
    assert result.block == 6
    assert any(token.kind == 5
               and token.effect_type == EffectType.DOUBLE_BLOCK
               and token.resource == Resource.PLAYER_BLOCK
               for token in mechanic_tokens(card))
