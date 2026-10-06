from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import FINISHER, STRIKE_GREEN
from spire_rl.game.content.board_game.cards.finisher import UPGRADED


def test_finisher_hits_once_per_previous_attack():
    cards = {card.key: card for card in (FINISHER, STRIKE_GREEN)}
    state = new_game(deck=(STRIKE_GREEN.key, STRIKE_GREEN.key, FINISHER.key),
                     cards=cards, hand_size=3, enemy_hp=20)
    for _ in range(2):
        state = step(state, PlayCard(state.hand.index(STRIKE_GREEN.key)))
    result = step(state, PlayCard(state.hand.index(FINISHER.key)))
    assert (state.enemy_hp, result.enemy_hp) == (18, 16)


def test_upgraded_finisher_doubles_each_hit_and_zero_prior_attacks_still_play():
    assert FINISHER.upgraded() is UPGRADED
    cards = {card.key: card for card in (UPGRADED, STRIKE_GREEN)}
    state = new_game(deck=(STRIKE_GREEN.key, UPGRADED.key), cards=cards,
                     hand_size=2, enemy_hp=20)
    after_strike = step(state, PlayCard(state.hand.index(STRIKE_GREEN.key)))
    assert step(after_strike, PlayCard(after_strike.hand.index(UPGRADED.key))).enemy_hp == 17
    alone = new_game(deck=(FINISHER.key,), cards={FINISHER.key: FINISHER}, hand_size=1)
    assert step(alone, PlayCard(0)).enemy_hp == alone.enemy_hp
