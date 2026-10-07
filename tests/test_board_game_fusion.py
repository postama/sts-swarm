from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, FUSION
from spire_rl.game.content.board_game.powers import ENERGY_UP


def test_fusion_and_upgrade_add_future_energy_at_source_cost():
    assert CARDS["BGFusion"] is FUSION
    assert CARDS["BGFusion+"] is FUSION.upgrade
    for card in (FUSION, FUSION.upgrade):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                         enemy_attack=0)
        played = step(state, PlayCard(0))
        assert played.energy == state.energy - card.cost
        assert played.power_stacks == {ENERGY_UP.key: 1}
        assert played.active_powers == [card.key]
        next_turn = step(played, EndTurn())
        assert next_turn.energy == state.max_energy + 1


def test_fusion_encoder_contains_linked_recharge_power():
    tokens = mechanic_tokens(FUSION)
    assert any(token.effect_type == EffectType.GAIN_ENERGY_PER_TURN for token in tokens)
    assert any(token.entity_type == 6 for token in tokens)
