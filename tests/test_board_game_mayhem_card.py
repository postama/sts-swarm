"""Playing Mayhem installs its clickable, end-turn Power."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseAutoplayOrder, EffectType, EndTurn,
                           EnemyDefinition, PlayCard,
                           PlayQueuedCard, ResolvePendingEndTurn, UsePower,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, MAYHEM, STRIKE_RED
from spire_rl.game.content.board_game.powers import MAYHEM as MAYHEM_POWER


@pytest.mark.parametrize("card,cost", ((MAYHEM, 2), (MAYHEM.upgrade, 1)))
def test_mayhem_card_and_upgrade_install_power_at_their_source_cost(card, cost):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = [STRIKE_RED.key]
    played = step(state, PlayCard(0))
    assert played.energy == 3 - cost
    assert played.power_stacks[MAYHEM_POWER.key] == 1
    assert played.active_powers == [card.key]
    assert UsePower(MAYHEM_POWER.key) in legal_actions(played)
    pending = step(played, EndTurn())
    chosen = step(pending, ChooseAutoplayOrder((0,)))
    queued = step(chosen, PlayQueuedCard())
    ended = step(queued, ResolvePendingEndTurn())
    assert ended.enemy_hp == 19
    assert ended.turn == state.turn + 1


def test_mayhem_card_encoder_contains_power_and_autoplay_rules():
    assert CARDS[MAYHEM.key] is MAYHEM
    assert CARDS[MAYHEM.upgrade.key] is MAYHEM.upgrade
    for card in (MAYHEM, MAYHEM.upgrade):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_POWER for token in tokens)
        assert any(token.effect_type == EffectType.DRAW_AND_QUEUE_PLAY for token in tokens)
        assert any(token.kind == 102 for token in tokens)


def test_mayhem_autoplay_attack_can_target_second_enemy():
    state = new_game(deck=(), cards=CARDS,
                     enemies=(EnemyDefinition("first", 8, 0),
                              EnemyDefinition("second", 8, 0)))
    state.hand = [MAYHEM.key]
    state.draw_pile = [STRIKE_RED.key]
    played = step(state, PlayCard(0))
    pending = step(played, EndTurn())
    chosen = step(pending, ChooseAutoplayOrder((0,)))
    assert PlayQueuedCard(enemy_index=1) in legal_actions(chosen)
    queued = step(chosen, PlayQueuedCard(enemy_index=1))
    assert [enemy.hp for enemy in queued.enemy_members] == [8, 7]
