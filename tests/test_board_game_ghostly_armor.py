import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, PlayCard, Resource, Target,
                           new_game, step)
from spire_rl.game.content.board_game.cards import GHOSTLY_ARMOR
from spire_rl.game.content.board_game.cards.ghostly_armor import UPGRADED


def test_ghostly_armor_blocks_two_or_exhausts_if_unplayed():
    state = new_game(deck=(GHOSTLY_ARMOR.key,),
                     cards={GHOSTLY_ARMOR.key: GHOSTLY_ARMOR}, hand_size=1)
    played = step(state, PlayCard(0))
    assert (played.block, played.energy) == (2, 2)
    unplayed = step(state, EndTurn())
    assert unplayed.exhaust_pile == [GHOSTLY_ARMOR.key]


def test_upgraded_ghostly_armor_blocks_three():
    assert GHOSTLY_ARMOR.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.block == 3


def test_source_ghostly_armor_uses_dexterity_when_played_and_exhausts_if_not():
    for card, printed_block in ((GHOSTLY_ARMOR, 2), (UPGRADED, 3)):
        state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1,
                         enemy_attack=2)
        state.player_dexterity = 1
        played = step(state, PlayCard(0))
        assert (played.block, played.discard_pile, played.exhaust_pile) == (
            printed_block + 1, [card.key], [])
        unplayed = step(state, EndTurn())
        assert (unplayed.player_hp, unplayed.exhaust_pile) == (28, [card.key])

        tokens = mechanic_tokens(card)
        assert any(token.kind == 5
                   and token.effect_type == EffectType.GAIN_BLOCK
                   and token.target == Target.ANY_PLAYER
                   and token.resource == Resource.PLAYER_BLOCK
                   and token.amount == math.log1p(printed_block)
                   for token in tokens)
        assert any(token.kind == 9 for token in tokens)
