from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, DiscardCards, Effect,
                           EffectType, EndTurn, PlayCard, Target, Trigger,
                           legal_actions, new_game, step)


DRAW_ON_DISCARD = CardDefinition("draw-on-discard", 0, (), playable=False,
                                 on_manual_discard_effects=(
                                     Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
                                 ))
DISCARD_TWO = CardDefinition("discard-two-trigger", 0, (
    Effect(EffectType.DISCARD_CHOSEN_HAND, 2, Target.SELF),
))
DRAWN = CardDefinition("drawn-trigger-test", 0, ())
FILLER = CardDefinition("filler-trigger-test", 0, ())
GENERATE_ON_DISCARD = CardDefinition("generate-on-discard", 0, (), playable=False,
                                     on_manual_discard_effects=(
                                         Effect(EffectType.ADD_TO_DISCARD, 1, Target.SELF,
                                                card=DRAWN),
                                     ))
CARDS = {card.key: card for card in (DRAW_ON_DISCARD, DISCARD_TWO, DRAWN,
                                    FILLER, GENERATE_ON_DISCARD)}


def test_manual_discard_triggers_card_after_selection():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [DISCARD_TWO.key, DRAW_ON_DISCARD.key, FILLER.key]
    state.draw_pile = [DRAWN.key]
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (DiscardCards((0, 1)),)
    after = step(pending, DiscardCards((0, 1)))
    assert after.hand == [DRAWN.key]
    assert after.discard_pile == [DISCARD_TWO.key, DRAW_ON_DISCARD.key, FILLER.key]
    assert after.pending_discard_count == 0


def test_end_turn_discard_does_not_trigger_manual_effect():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [GENERATE_ON_DISCARD.key]
    after = step(state, EndTurn())
    assert DRAWN.key not in (*after.hand, *after.draw_pile, *after.discard_pile)


def test_manual_discard_is_encoded_as_trigger():
    tokens = mechanic_tokens(DRAW_ON_DISCARD)
    assert any(token.trigger == Trigger.MANUAL_DISCARD for token in tokens)
    assert any(token.effect_type == EffectType.DRAW_CARDS for token in tokens)


def test_discard_callbacks_resolve_between_selected_cards():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [DISCARD_TWO.key, GENERATE_ON_DISCARD.key, FILLER.key]
    pending = step(state, PlayCard(0))
    result = step(pending, DiscardCards((0, 1)))
    assert result.discard_pile == [DISCARD_TWO.key, GENERATE_ON_DISCARD.key,
                                   DRAWN.key, FILLER.key]
    assert result.cards_discarded_this_turn == 2
