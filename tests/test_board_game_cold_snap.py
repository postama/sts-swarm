from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, COLD_SNAP
from spire_rl.game.content.board_game.orbs import FROST


def test_cold_snap_damage_then_frost_channel_and_upgrade():
    assert CARDS["BGColdSnap"] is COLD_SNAP
    assert CARDS["BGColdSnap+"] is COLD_SNAP.upgrade
    for card, damage in ((COLD_SNAP, 2), (COLD_SNAP.upgrade, 3)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1, enemy_attack=0)
        state.enemy_block = 1
        result = step(state, PlayCard(0))
        assert result.enemy_hp == state.enemy_hp - (damage - 1)
        assert result.orbs == [FROST]
        assert result.energy == state.energy - 2


def test_cold_snap_encoder_contains_both_attack_and_frost():
    tokens = mechanic_tokens(COLD_SNAP)
    assert any(token.entity_type == 5 for token in tokens)
    assert any(token.kind == 17 for token in tokens)


def test_cold_snap_channels_frost_after_attack_when_orb_slot_is_full():
    state = new_game(deck=(COLD_SNAP.key,), cards=CARDS, hand_size=1,
                     orb_slots=1, enemy_attack=0)
    state.orbs = [FROST]
    result = step(state, PlayCard(0))
    assert result.enemy_hp == state.enemy_hp - 2
    assert result.block == 1  # The displaced Frost orb evokes on channel.
    assert result.orbs == [FROST]
    effects = [token.effect_type for token in mechanic_tokens(COLD_SNAP)
               if token.effect_type]
    assert effects[:2] == [EffectType.DEAL_DAMAGE, EffectType.CHANNEL_ORB]
    assert effects[2:] == [EffectType.GAIN_BLOCK, EffectType.GAIN_BLOCK]
