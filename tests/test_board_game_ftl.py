import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import FTL
from spire_rl.game.content.board_game.cards.ftl import UPGRADED
from spire_rl.game.definitions import CardDefinition


def test_ftl_draws_when_first_card_played_and_damages_enemy():
    filler = CardDefinition("filler", 0, ())
    state = new_game(deck=(FTL.key,), cards={FTL.key: FTL, filler.key: filler},
                     hand_size=1, enemy_hp=20)
    state.draw_pile.append(filler.key)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.hand, result.cards_played_this_turn) == (
        19, [filler.key], 1
    )


def test_ftl_does_not_draw_after_another_card_and_upgrade_damages_twice_as_much():
    assert FTL.upgraded() is UPGRADED
    filler = CardDefinition("filler", 0, ())
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED,
                                                 filler.key: filler},
                     hand_size=1, enemy_hp=20)
    state.hand.append(filler.key)
    state.draw_pile.append(filler.key)
    first = step(state, PlayCard(state.hand.index(filler.key)))
    result = step(first, PlayCard(first.hand.index(UPGRADED.key)))
    assert (result.enemy_hp, result.hand, result.draw_pile) == (
        18, [], [filler.key]
    )


@pytest.mark.parametrize("card,damage", ((FTL, 1), (UPGRADED, 2)))
def test_ftl_first_play_draws_even_when_attack_is_fully_blocked(card, damage):
    filler = CardDefinition("ftl-draw", 0, ())
    state = new_game(deck=(card.key,), cards={card.key: card, filler.key: filler},
                     hand_size=1, enemy_hp=20)
    state.enemy_block = damage
    state.draw_pile = [filler.key]
    played = step(state, PlayCard(0))
    assert played.enemy_hp == state.enemy_hp
    assert played.enemy_block == 0
    assert played.hand == [filler.key]
    tokens = mechanic_tokens(card)
    assert [token.effect_type for token in tokens if token.effect_type] == [
        EffectType.DEAL_DAMAGE, EffectType.DRAW_CARDS_IF_FIRST_PLAY,
    ]
    assert any(token.kind == 308
               and token.resource == Resource.CARDS_PLAYED_THIS_TURN
               for token in tokens)
