from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, IRON_WAVE


def test_base_iron_wave_deals_damage_and_grants_block():
    state = new_game(deck=(IRON_WAVE.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert IRON_WAVE.cost == 1
    assert (result.enemy_hp, result.block, result.energy) == (29, 1, 2)
