import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, PlayCard, Resource,
                           new_game, step)
from spire_rl.game.content.board_game.cards import MACHINE_LEARNING
from spire_rl.game.content.board_game.cards.machine_learning import UPGRADED
from spire_rl.game.definitions import CardDefinition


def test_machine_learning_draws_extra_card_on_next_turn():
    filler = CardDefinition("filler", 0, ())
    state = new_game(deck=(MACHINE_LEARNING.key,),
                     cards={MACHINE_LEARNING.key: MACHINE_LEARNING, filler.key: filler},
                     hand_size=1, enemy_attack=0)
    state.draw_pile.extend((filler.key, filler.key))
    played = step(state, PlayCard(0))
    assert (played.energy, played.active_powers, played.hand) == (
        2, [MACHINE_LEARNING.key], []
    )
    next_turn = step(played, EndTurn())
    assert (next_turn.hand, next_turn.extra_draw_per_turn) == (
        [filler.key, filler.key], 1
    )


def test_upgraded_machine_learning_costs_zero():
    assert MACHINE_LEARNING.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED},
                     hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.energy, result.extra_draw_per_turn) == (3, 1)


def test_machine_learning_extra_draw_persists_each_turn_and_is_encoded():
    filler = CardDefinition("filler", 0, ())
    state = new_game(deck=(MACHINE_LEARNING.key,),
                     cards={MACHINE_LEARNING.key: MACHINE_LEARNING,
                            filler.key: filler},
                     hand_size=1, enemy_attack=0)
    state.draw_pile.extend((filler.key,) * 4)
    played = step(state, PlayCard(0))
    second = step(played, EndTurn())
    third = step(second, EndTurn())
    assert len(second.hand) == len(third.hand) == 2
    assert third.extra_draw_per_turn == 1
    assert any(token.effect_type == EffectType.GAIN_DRAW_PER_TURN
               and token.resource == Resource.DRAW_PILE_CARDS
               and token.amount == math.log1p(1)
               for token in mechanic_tokens(MACHINE_LEARNING))
