from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, RECURSION
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING


def test_recursion_and_upgrade_evoke_then_rechannel_selected_orb():
    assert CARDS["BGRecursion"] is RECURSION
    assert CARDS["BGRecursion+"] is RECURSION.upgrade
    for card in (RECURSION, RECURSION.upgrade):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1, enemy_attack=0)
        state.orbs = [LIGHTNING, FROST]
        assert legal_actions(state) == (PlayCard(0, 0), PlayCard(0, 1), EndTurn())
        result = step(state, PlayCard(0, 0))
        assert result.enemy_hp == state.enemy_hp - 2
        assert result.orbs == [FROST, LIGHTNING]
        assert result.energy == state.energy - card.cost


def test_recursion_encoder_distinguishes_rechannel_from_plain_evoke():
    token = mechanic_tokens(RECURSION)[-1]
    assert token.effect_type == EffectType.RECURSE_ORB
