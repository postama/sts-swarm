from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import PlayCard, Resource, Target, new_game, step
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


def test_source_power_through_preserves_any_player_block_target():
    for card in (POWER_THROUGH, POWER_THROUGH.upgrade):
        tokens = [token for token in mechanic_tokens(card) if token.kind == 5]
        assert tokens[0].effect_type == EffectType.GAIN_BLOCK
        assert tokens[0].target == Target.ANY_PLAYER
        assert tokens[0].resource == Resource.PLAYER_BLOCK
        assert tokens[1].effect_type == EffectType.ADD_TO_DRAW_TOP
        assert tokens[1].resource == Resource.DRAW_PILE_CARDS
