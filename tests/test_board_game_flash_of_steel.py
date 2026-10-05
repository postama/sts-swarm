from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, FLASH_OF_STEEL


def test_flash_of_steel_deals_damage_draws_and_exhausts():
    state = new_game(deck=(FLASH_OF_STEEL.key,) * 2, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy, len(result.hand)) == (29, 3, 1)
    assert result.exhaust_pile == [FLASH_OF_STEEL.key]


def test_upgraded_flash_of_steel_does_not_exhaust():
    upgraded = FLASH_OF_STEEL.upgraded()
    state = new_game(deck=(upgraded.key,) * 2, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.enemy_hp == 29
    assert result.hand == [upgraded.key]
    assert result.discard_pile == [upgraded.key]
    assert result.exhaust_pile == []
