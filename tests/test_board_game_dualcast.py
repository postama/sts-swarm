from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, Target, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, DUALCAST
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING


def test_dualcast_choices_evoke_selected_orb_twice_and_remove_it():
    assert CARDS["BGDualcast"] is DUALCAST
    assert CARDS["BGDualcast+"] is DUALCAST.upgrade
    for card in (DUALCAST, DUALCAST.upgrade):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1, enemy_attack=0)
        state.orbs = [LIGHTNING, FROST]
        assert legal_actions(state) == (PlayCard(0, 0), PlayCard(0, 1), EndTurn())
        lightning = step(state, PlayCard(0, 0))
        assert lightning.enemy_hp == state.enemy_hp - 4
        assert lightning.orbs == [FROST]
        assert lightning.energy == state.energy - card.cost
        frost = step(state, PlayCard(0, 1))
        assert frost.block == 2
        assert frost.orbs == [LIGHTNING]
        assert state.orbs == [LIGHTNING, FROST]


def test_dualcast_encoder_identifies_count_and_chosen_orb_target():
    token = mechanic_tokens(DUALCAST)[-1]
    assert token.effect_type == EffectType.EVOKE_ORB
    assert token.target == Target.CHOSEN_ORB
    assert token.amount > 0
