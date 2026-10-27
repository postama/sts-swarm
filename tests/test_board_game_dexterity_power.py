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


def test_source_dexterity_allows_negative_stacks_and_removes_zero_power():
    grant = CardDefinition("grant_negative_dexterity", 0, (
        Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=DEXTERITY),
    ))
    lose = CardDefinition("lose_dexterity", 0, (
        Effect(EffectType.LOSE_DEXTERITY, 3, Target.SELF),
    ))
    block = CardDefinition("block_with_negative_dexterity", 0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    ))
    regain = CardDefinition("regain_dexterity", 0, (
        Effect(EffectType.GAIN_DEXTERITY, 1, Target.SELF),
    ))
    cards = {card.key: card for card in (grant, lose, block, regain)}
    state = new_game(deck=(), cards=cards)
    state.hand = [grant.key, lose.key, block.key, regain.key]
    negative = step(step(state, PlayCard(0)), PlayCard(0))
    assert negative.player_dexterity == negative.power_stacks[DEXTERITY.key] == -1
    blocked = step(negative, PlayCard(0))
    assert blocked.block == 0
    restored = step(blocked, PlayCard(0))
    assert restored.player_dexterity == 0
    assert DEXTERITY.key not in restored.power_stacks
