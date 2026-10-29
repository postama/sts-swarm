from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.definitions import (CardDefinition, Effect, EffectType,
                                        Resource, Target)


def test_draws_only_when_card_is_first_play_of_turn():
    draw = CardDefinition("draw", 0, (
        Effect(EffectType.DRAW_CARDS_IF_FIRST_PLAY, 1, Target.SELF),
    ))
    filler = CardDefinition("filler", 0, ())
    cards = {card.key: card for card in (draw, filler)}
    state = new_game(deck=(draw.key,), cards=cards, hand_size=1, enemy_attack=0)
    state.draw_pile.append(filler.key)
    first = step(state, PlayCard(0))
    assert first.hand == [filler.key]
    assert (first.cards_played_this_turn, state.cards_played_this_turn) == (1, 0)

    state.hand.append(filler.key)
    after_filler = step(state, PlayCard(state.hand.index(filler.key)))
    later = step(after_filler, PlayCard(after_filler.hand.index(draw.key)))
    assert later.hand == []
    assert later.draw_pile == [filler.key]
    tokens = mechanic_tokens(draw)
    assert any(token.effect_type == EffectType.DRAW_CARDS_IF_FIRST_PLAY
               and token.resource == Resource.DRAW_PILE_CARDS for token in tokens)
    assert any(token.kind == 308
               and token.resource == Resource.CARDS_PLAYED_THIS_TURN
               for token in tokens)


def test_first_card_condition_resets_next_turn():
    draw = CardDefinition("draw", 0, (
        Effect(EffectType.DRAW_CARDS_IF_FIRST_PLAY, 1, Target.SELF),
    ))
    state = new_game(deck=(draw.key,), cards={draw.key: draw}, hand_size=1,
                     enemy_attack=0)
    played = step(state, PlayCard(0))
    next_turn = step(played, EndTurn())
    assert next_turn.cards_played_this_turn == 0
    assert next_turn.hand == [draw.key]
