from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, Effect, EffectType, EndTurn, Resource,
                           PotionDefinition, Target, Trigger, UsePotion,
                           new_game, step)
from spire_rl.game.content.board_game.cards.injury import CARD as INJURY
from spire_rl.game.content.board_game.cards.dazed import CARD as DAZED
from spire_rl.game.content.board_game.cards.strike_red import CARD as STRIKE
from spire_rl.game.content.board_game.relics import DU_VU_DOLL, RELICS


DRAW = PotionDefinition("du-vu-draw", (
    Effect(EffectType.DRAW_CARDS, 3, Target.SELF),
))
CARDS = {card.key: card for card in (INJURY, DAZED, STRIKE)}


def test_du_vu_doll_gains_temporary_strength_per_curse_draw():
    state = new_game(deck=(), cards=CARDS, relics=(DU_VU_DOLL,),
                     potions=(DRAW,), enemy_attack=0)
    state.draw_pile = [STRIKE.key] * 3 + [STRIKE.key, INJURY.key, INJURY.key]
    drawn = step(state, UsePotion(0))
    assert (drawn.player_strength, drawn.temporary_strength) == (2, 2)
    assert drawn.hand == [INJURY.key, INJURY.key, STRIKE.key]
    next_turn = step(drawn, EndTurn())
    assert (next_turn.player_strength, next_turn.temporary_strength) == (0, 0)


def test_du_vu_doll_respects_strength_cap_and_non_curses():
    state = new_game(deck=(), cards=CARDS, relics=(DU_VU_DOLL,),
                     potions=(DRAW,), enemy_attack=0)
    state.player_strength = 7
    state.draw_pile = [STRIKE.key, INJURY.key, INJURY.key]
    drawn = step(state, UsePotion(0))
    assert (drawn.player_strength, drawn.temporary_strength) == (8, 1)


def test_du_vu_doll_ignores_status_draws():
    state = new_game(deck=(), cards=CARDS, relics=(DU_VU_DOLL,),
                     potions=(DRAW,), enemy_attack=0)
    state.draw_pile = [STRIKE.key, DAZED.key, INJURY.key]
    drawn = step(state, UsePotion(0))
    assert (drawn.player_strength, drawn.temporary_strength) == (1, 1)


def test_du_vu_doll_is_registered_with_curse_draw_trigger():
    assert RELICS[DU_VU_DOLL.key] is DU_VU_DOLL
    tokens = mechanic_tokens(DU_VU_DOLL)
    assert any(t.trigger == Trigger.CARD_DRAW for t in tokens)
    assert any(t.kind == 52 and t.card_kind == CardKind.CURSE for t in tokens)
    assert any(t.effect_type == EffectType.GAIN_TEMP_STRENGTH
               and t.resource == Resource.PLAYER_STRENGTH for t in tokens)
