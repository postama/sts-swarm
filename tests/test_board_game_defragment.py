from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, DEFRAGMENT
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING


def test_defragment_boosts_orb_passives_and_upgrade_loses_ethereal():
    assert CARDS["BGDefragment"] is DEFRAGMENT
    assert CARDS["BGDefragment+"] is DEFRAGMENT.upgrade
    assert DEFRAGMENT.ethereal and not DEFRAGMENT.upgrade.ethereal
    for card in (DEFRAGMENT, DEFRAGMENT.upgrade):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                         enemy_attack=3)
        state.orbs = [LIGHTNING, FROST]
        played = step(state, PlayCard(0))
        assert played.orb_passive_bonus == 1
        assert played.power_stacks == {"BGOrbEndOfTurnPower": 1}
        assert played.active_powers == [card.key]
        after = step(played, EndTurn())
        assert after.enemy_hp == state.enemy_hp - 2
        assert after.player_hp == state.player_hp - 1


def test_defragment_encodes_timing_bonus_and_ethereal_upgrade():
    tokens = mechanic_tokens(DEFRAGMENT)
    assert any(token.effect_type == EffectType.GAIN_ORB_PASSIVE_BONUS for token in tokens)
    assert any(token.kind == 9 for token in tokens)
    assert not any(token.kind == 9 for token in mechanic_tokens(DEFRAGMENT.upgrade))


def test_unplayed_defragment_exhausts_only_before_upgrade():
    for card, exhausts in ((DEFRAGMENT, True),
                           (DEFRAGMENT.upgrade, False)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                         enemy_attack=0)
        ended = step(state, EndTurn())
        assert (card.key in ended.exhaust_pile) is exhausts
        assert (card.key in ended.hand) is not exhausts
        assert ended.orb_passive_bonus == 0
