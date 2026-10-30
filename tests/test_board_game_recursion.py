from spire_rl.encoding.entity_encoder import mechanic_tokens
import math

from spire_rl.game import (EffectType, EndTurn, PlayCard, Target,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, RECURSION
from spire_rl.game.content.board_game.orbs import DARK, FROST, LIGHTNING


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
    assert token.target == Target.CHOSEN_ORB
    assert token.amount == math.log1p(1)


def test_recursion_evokes_dark_then_rechannels_after_removal():
    state = new_game(deck=(RECURSION.key,), cards=CARDS, hand_size=1,
                     orb_slots=3, enemy_attack=0)
    state.orbs = [DARK, FROST, DARK]
    state.powers_played_this_combat = 1

    result = step(state, PlayCard(0, 0))

    assert result.enemy_hp == state.enemy_hp - 4
    assert result.orbs == [FROST, DARK, DARK]
    assert result.block == state.block
