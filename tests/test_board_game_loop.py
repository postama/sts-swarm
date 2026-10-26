from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EndTurn,
                           EnemyDefinition, PlayCard, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, LOOP
from spire_rl.game.content.board_game.orbs import DARK, FROST, LIGHTNING
from spire_rl.game.content.board_game.powers import LOOP as LOOP_POWER


def test_loop_and_upgrade_repeat_eligible_orb_passive_at_end_turn():
    assert CARDS["BGLoop"] is LOOP
    assert CARDS["BGLoop+"] is LOOP.upgrade
    for card, repeats in ((LOOP, 1), (LOOP.upgrade, 2)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                         enemy_attack=3)
        state.orbs = [DARK, FROST]
        played = step(state, PlayCard(0))
        assert played.power_stacks == {LOOP_POWER.key: repeats}
        assert played.orb_loops == [repeats]
        assert legal_actions(played) == (EndTurn((1,)),)
        result = step(played, EndTurn((1,)))
        assert result.player_hp == state.player_hp - (2 - repeats)
        assert result.enemy_hp == state.enemy_hp


def test_loop_encoder_includes_linked_power_and_end_turn_timing():
    tokens = mechanic_tokens(LOOP)
    assert any(token.entity_type == 6 for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_ORB_LOOP for token in tokens)
    assert mechanic_tokens(LOOP) != mechanic_tokens(LOOP.upgrade)


def test_loop_card_and_upgrade_repeat_lightning_with_independent_targets():
    enemies = (EnemyDefinition("first", 6, 0), EnemyDefinition("second", 6, 0))
    for card, hits in ((LOOP, 2), (LOOP.upgrade, 3)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                         enemies=enemies, orb_slots=1)
        state.orbs = [LIGHTNING]
        played = step(state, PlayCard(0))
        assert played.energy == state.energy - 1
        pending = step(played, EndTurn((0,)))
        for hit in range(hits):
            assert legal_actions(pending) == (ChooseEnemyTarget(0),
                                              ChooseEnemyTarget(1))
            pending = step(pending, ChooseEnemyTarget(1))
            assert [enemy.hp for enemy in pending.enemy_members] == [6, 5 - hit]
        assert pending.turn == state.turn + 1
