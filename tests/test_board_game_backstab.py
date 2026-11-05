from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import BACKSTAB
from spire_rl.game.content.board_game.cards.backstab import UPGRADED


def test_backstab_bonus_against_full_hp_enemy_then_exhausts():
    state = new_game(deck=(BACKSTAB.key,), cards={BACKSTAB.key: BACKSTAB}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.exhaust_pile, result.energy) == (26, [BACKSTAB.key], 3)


def test_upgraded_backstab_base_damage_four():
    assert BACKSTAB.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    state.enemy_hp = 29
    assert step(state, PlayCard(0)).enemy_hp == 25


def test_backstab_full_hp_bonus_and_upgrade_are_encoded():
    for card, base_damage in ((BACKSTAB, 2), (UPGRADED, 4)):
        state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1)
        state.enemy_hp = 29
        result = step(state, PlayCard(0))
        assert result.enemy_hp == 29 - base_damage
        assert result.exhaust_pile == [card.key]

        token = next(t for t in mechanic_tokens(card) if t.effect_type)
        assert token.amount == log1p(base_damage)
        assert token.bonus_if_enemy_full_hp == log1p(2)
