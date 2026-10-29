from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, CLUMSY, FEEL_NO_PAIN
from spire_rl.game.content.board_game.cards.feel_no_pain import POWER as FEEL_NO_PAIN_POWER


def test_clumsy_cannot_be_played_and_exhausts_at_turn_end():
    assert CARDS[CLUMSY.key] is CLUMSY
    state = new_game(deck=(CLUMSY.key,), cards={CLUMSY.key: CLUMSY}, hand_size=1,
                     enemy_attack=0)
    assert PlayCard(0) not in legal_actions(state)
    after = step(state, EndTurn())
    assert after.exhaust_pile == [CLUMSY.key]
    assert CLUMSY.key not in after.hand + after.draw_pile + after.discard_pile
    assert state.exhaust_pile == []


def test_clumsy_encoder_marks_unplayable_and_ethereal():
    kinds = {token.kind for token in mechanic_tokens(CLUMSY)}
    assert {9, 10} <= kinds


def test_clumsy_end_turn_exhaust_triggers_feel_no_pain_before_attack():
    state = new_game(deck=(), cards=CARDS, enemy_attack=1)
    state.hand = [FEEL_NO_PAIN.key, CLUMSY.key]
    active = step(state, PlayCard(0))
    assert active.power_stacks[FEEL_NO_PAIN_POWER.key] == 1
    ended = step(active, EndTurn())
    assert CLUMSY.key in ended.exhaust_pile
    assert ended.player_hp == state.player_hp
