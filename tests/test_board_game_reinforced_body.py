from spire_rl.encoding import SemanticEntityEncoder
from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import ChooseEnemyTarget, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, JUGGERNAUT, REINFORCED_BODY
from spire_rl.game.definitions import EffectType


def test_reinforced_body_requires_one_energy_and_gains_x_plus_one_block():
    assert CARDS[REINFORCED_BODY.key] is REINFORCED_BODY
    state = new_game(deck=(REINFORCED_BODY.key,),
                     cards={REINFORCED_BODY.key: REINFORCED_BODY}, hand_size=1)
    assert PlayCard(0, x_energy=0) not in legal_actions(state)
    assert PlayCard(0, x_energy=2) in legal_actions(state)
    state.player_dexterity = 1
    played = step(state, PlayCard(0, x_energy=2))
    assert (played.block, played.energy) == (4, 1)


def test_upgraded_reinforced_body_gains_block_twice_with_dexterity():
    upgraded = REINFORCED_BODY.upgrade
    assert upgraded is not None and CARDS[upgraded.key] is upgraded
    state = new_game(deck=(upgraded.key,), cards={upgraded.key: upgraded}, hand_size=1)
    state.player_dexterity = 1
    zero = step(state, PlayCard(0, x_energy=0))
    two = step(state, PlayCard(0, x_energy=2))
    assert (zero.block, zero.energy) == (2, 3)
    assert (two.block, two.energy) == (6, 1)
    assert state.block == 0


def test_reinforced_body_encoding_retains_x_minimum_and_double_gain():
    base = mechanic_tokens(REINFORCED_BODY)
    upgrade = mechanic_tokens(REINFORCED_BODY.upgrade)
    assert any(token.kind == 24 and token.amount > 0 for token in base)
    assert [token.effect_type for token in upgrade if token.kind == 5].count(
        EffectType.GAIN_BLOCK) == 2
    assert any(token.x_amount_per_energy > 0 for token in upgrade)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(REINFORCED_BODY).shape == (16,)


def test_upgraded_reinforced_body_two_block_grants_trigger_juggernaut_twice():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [JUGGERNAUT.key, REINFORCED_BODY.upgrade.key]
    powered = step(state, PlayCard(0))

    first_target = step(powered, PlayCard(0, x_energy=1))
    assert first_target.block == 1
    assert first_target.pending_enemy_target_effects
    second_target = step(first_target, ChooseEnemyTarget(0))
    assert second_target.block == 2
    assert second_target.pending_enemy_target_effects
    result = step(second_target, ChooseEnemyTarget(0))

    assert result.enemy_hp == state.enemy_hp - 2
    assert result.energy == 0
