from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, GLACIER
from spire_rl.game.content.board_game.orbs import FROST


def test_glacier_gains_card_block_then_channels_frost():
    assert CARDS["BGGlacier"] is GLACIER
    assert CARDS["BGGlacier+"] is GLACIER.upgrade
    for card, block in ((GLACIER, 2), (GLACIER.upgrade, 3)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1, enemy_attack=0)
        state.player_dexterity = 1
        result = step(state, PlayCard(0))
        assert result.block == block + 1
        assert result.orbs == [FROST]
        assert result.energy == 1


def test_glacier_encodes_block_and_orb_separately():
    tokens = mechanic_tokens(GLACIER)
    assert tokens[3].effect_type == EffectType.GAIN_BLOCK
    assert tokens[4].effect_type == EffectType.CHANNEL_ORB
    assert any(token.entity_type == 5 for token in tokens)
