from spire_rl.encoding import SemanticEntityEncoder
from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, MULTI_CAST
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING
from spire_rl.game.definitions import EffectType, Target


def test_multi_cast_selects_orb_then_evokes_it_x_times():
    assert CARDS[MULTI_CAST.key] is MULTI_CAST
    state = new_game(deck=(MULTI_CAST.key,), cards={MULTI_CAST.key: MULTI_CAST},
                     hand_size=1)
    state.orbs = [LIGHTNING, FROST]
    assert PlayCard(0, x_energy=0) in legal_actions(state)
    assert PlayCard(0, 0, 2) in legal_actions(state)
    assert PlayCard(0, 1, 2) in legal_actions(state)
    after = step(state, PlayCard(0, 0, 2))
    assert (after.enemy_hp, after.orbs, after.energy) == (26, [FROST], 1)
    assert state.orbs == [LIGHTNING, FROST]


def test_upgraded_multi_cast_evokes_once_for_zero_energy():
    upgraded = MULTI_CAST.upgrade
    assert upgraded is not None and CARDS[upgraded.key] is upgraded
    state = new_game(deck=(upgraded.key,), cards={upgraded.key: upgraded},
                     hand_size=1)
    state.orbs = [LIGHTNING]
    assert PlayCard(0, 0, 0) in legal_actions(state)
    assert PlayCard(0, x_energy=0) not in legal_actions(state)
    after = step(state, PlayCard(0, 0, 0))
    assert (after.enemy_hp, after.orbs, after.energy) == (28, [], 3)


def test_multi_cast_encoder_exposes_chosen_orb_and_x_amount():
    upgraded = MULTI_CAST.upgrade
    assert upgraded is not None
    tokens = mechanic_tokens(upgraded)
    assert any(token.effect_type == EffectType.EVOKE_ORB
               and token.target == Target.CHOSEN_ORB
               and token.amount > 0 and token.x_amount_per_energy > 0
               for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(upgraded).shape == (16,)
