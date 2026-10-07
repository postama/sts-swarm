from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, POWER_THROUGH
from spire_rl.game.definitions import EffectType


def test_power_through_block_and_generated_dazed_upgrade():
    for card, block in ((POWER_THROUGH, 3), (POWER_THROUGH.upgrade, 4)):
        assert CARDS[card.key] is card
        state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1)
        state.player_dexterity = 1
        after = step(state, PlayCard(0))
        assert (after.block, after.energy, after.draw_pile) == (block + 1, 2, ["BGDazed"])
        assert state.block == 0


def test_power_through_encodes_block_and_draw_pile_status():
    tokens = mechanic_tokens(POWER_THROUGH)
    assert [token.effect_type for token in tokens if token.kind == 5][:2] == [
        EffectType.GAIN_BLOCK, EffectType.ADD_TO_DRAW_TOP]
    assert any(token.kind == 12 for token in tokens)
