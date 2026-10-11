from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, Stance, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, CRESCENDO, INJURY
from spire_rl.game.content.board_game.relics import DU_VU_DOLL


def test_crescendo_enters_wrath_and_exhausts_without_spending_energy():
    state = new_game(deck=(CRESCENDO.key,), cards=CARDS,
                     enemy_attack=0, hand_size=1)
    played = step(state, PlayCard(0))
    assert (played.stance, played.energy, played.exhaust_pile) == (
        Stance.WRATH, 3, [CRESCENDO.key])


def test_upgraded_crescendo_draws_after_entering_wrath_and_fires_draw_trigger():
    card = CRESCENDO.upgraded()
    state = new_game(deck=(), cards=CARDS, relics=(DU_VU_DOLL,), enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = [INJURY.key]
    played = step(state, PlayCard(0))
    assert (played.stance, played.hand, played.temporary_strength) == (
        Stance.WRATH, [INJURY.key], 1)
    assert played.exhaust_pile == [card.key]


def test_crescendo_variants_retain_and_encode_stance_before_draw():
    assert CARDS[CRESCENDO.key] is CRESCENDO
    assert CARDS[CRESCENDO.upgraded().key] is CRESCENDO.upgraded()
    state = new_game(deck=(CRESCENDO.key,), cards=CARDS,
                     enemy_attack=0, hand_size=1)
    assert step(state, EndTurn()).hand == [CRESCENDO.key]
    tokens = mechanic_tokens(CRESCENDO.upgraded())
    stance_position = next(i for i, token in enumerate(tokens)
                           if token.kind == 5 and token.effect_type == EffectType.CHANGE_STANCE)
    draw_position = next(i for i, token in enumerate(tokens)
                         if token.kind == 5 and token.effect_type == EffectType.DRAW_CARDS)
    assert stance_position < draw_position
    assert any(token.kind == 7 for token in tokens)
    assert any(token.kind == 8 for token in tokens)
