from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           Resource, Target, new_game, step)
from spire_rl.game.content.board_game.powers import DEXTERITY, POWERS


def test_source_dexterity_power_modifies_card_block_and_tracks_stacks():
    assert POWERS[DEXTERITY.key] is DEXTERITY
    grant = CardDefinition("grant_source_dexterity", 0, (
        Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=DEXTERITY),
    ))
    block = CardDefinition("source_dexterity_block", 0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    ))
    state = new_game(deck=(), cards={grant.key: grant, block.key: block})
    state.hand = [grant.key, block.key]
    active = step(state, PlayCard(0))
    result = step(active, PlayCard(0))
    assert active.player_dexterity == active.power_stacks[DEXTERITY.key] == 2
    assert result.block == 3
    assert any(token.kind == 129 and token.resource == Resource.PLAYER_DEXTERITY
               for token in mechanic_tokens(DEXTERITY))
    assert SemanticEntityEncoder()(DEXTERITY).shape == (64,)
