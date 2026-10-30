from spire_rl.encoding import SemanticEntityEncoder
from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EnemyDefinition, PlayCard,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, TEMPEST
from spire_rl.game.content.board_game.orbs import LIGHTNING
from spire_rl.game.definitions import EffectType


def test_tempest_spends_chosen_energy_and_channels_lightning():
    assert CARDS[TEMPEST.key] is TEMPEST
    state = new_game(deck=(TEMPEST.key,), cards={TEMPEST.key: TEMPEST}, hand_size=1)
    assert PlayCard(0, x_energy=2) in legal_actions(state)
    played = step(state, PlayCard(0, x_energy=2))
    assert (played.energy, played.orbs, played.exhaust_pile) == (
        1, [LIGHTNING, LIGHTNING], [TEMPEST.key])
    assert (state.energy, state.orbs) == (3, [])


def test_upgraded_tempest_channels_one_extra_even_at_zero_energy():
    upgraded = TEMPEST.upgrade
    assert upgraded is not None
    assert CARDS[upgraded.key] is upgraded
    state = new_game(deck=(upgraded.key,), cards={upgraded.key: upgraded}, hand_size=1)
    played = step(state, PlayCard(0, x_energy=0))
    assert (played.energy, played.orbs, played.exhaust_pile) == (
        3, [LIGHTNING], [upgraded.key])


def test_tempest_encoder_exposes_x_energy_and_upgrade_bonus():
    upgraded = TEMPEST.upgrade
    assert upgraded is not None
    tokens = mechanic_tokens(upgraded)
    assert any(token.kind == 24 for token in tokens)
    assert any(token.effect_type == EffectType.CHANNEL_ORB
               and token.x_repeat_per_energy > 0 and token.x_bonus_repeats > 0
               for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(upgraded).shape == (16,)


def test_upgraded_tempest_full_row_evokes_once_per_channel_with_target_choices():
    upgraded = TEMPEST.upgraded()
    enemies = (EnemyDefinition("first", 10, 0),
               EnemyDefinition("second", 10, 0))
    state = new_game(deck=(), cards=CARDS, enemies=enemies, orb_slots=1)
    state.hand = [upgraded.key]
    state.orbs = [LIGHTNING]

    first = step(state, PlayCard(0, x_energy=1))
    assert legal_actions(first) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    second = step(first, ChooseEnemyTarget(0))
    assert legal_actions(second) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    result = step(second, ChooseEnemyTarget(1))

    assert [enemy.hp for enemy in result.enemy_members] == [8, 8]
    assert result.orbs == [LIGHTNING]
    assert (result.energy, result.exhaust_pile) == (2, [upgraded.key])
