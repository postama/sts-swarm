from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (EffectType, PlayCard, ReplayCard, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import BURST, CARDS
from spire_rl.game.content.board_game.powers import BURST as BURST_POWER


def test_burst_grants_skill_replay_and_cannot_be_replayed_itself():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [BURST.key, "BGDefend_G", BURST.key]
    played = step(state, PlayCard(0))
    assert played.skill_replays == 1
    assert played.power_stacks[BURST_POWER.key] == 1
    assert played.energy == state.energy - 1
    assert PlayCard(1) not in legal_actions(played)
    first = step(played, PlayCard(0))
    assert first.pending_skill_replay == "BGDefend_G"
    second = step(first, ReplayCard())
    assert second.block == 2
    assert second.skill_replays == 0
    assert PlayCard(0) in legal_actions(second)


def test_upgraded_burst_costs_zero_and_keeps_copy_restriction():
    assert CARDS[BURST.key] is BURST
    assert CARDS[BURST.upgrade.key] is BURST.upgrade
    assert not BURST.copyable and not BURST.upgrade.copyable
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [BURST.upgrade.key]
    played = step(state, PlayCard(0))
    assert played.energy == state.energy
    assert played.skill_replays == 1


def test_burst_encoder_marks_power_choice_restrictions():
    tokens = mechanic_tokens(BURST)
    assert any(t.effect_type == EffectType.GRANT_SKILL_REPLAY for t in tokens)
    assert any(t.kind == 32 for t in tokens)
    assert any(t.kind == 33 for t in tokens)
    assert SemanticEntityEncoder()(BURST).shape == (64,)
