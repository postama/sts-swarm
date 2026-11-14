from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EndTurn,
                           EnemyDefinition, PlayCard, Trigger, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, STORM
from spire_rl.game.content.board_game.orbs import LIGHTNING
from spire_rl.game.content.board_game.powers import STORM as STORM_POWER


def test_storm_card_applies_stacks_and_channels_next_turn():
    for card, stacks in ((STORM, 1), (STORM.upgraded(), 2)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                         enemy_attack=0)
        state.orb_slots = 3
        played = step(state, PlayCard(0))
        assert played.power_stacks[STORM_POWER.key] == stacks
        assert played.active_powers == [card.key]
        assert played.orbs == []
        result = step(played, EndTurn())
        assert result.orbs == [LIGHTNING] * stacks


def test_storm_encoder_links_power_and_post_draw_timing():
    for card in (STORM, STORM.upgraded()):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert any(t.effect_type == EffectType.APPLY_POWER for t in tokens)
        assert any(t.trigger == Trigger.TURN_START_AFTER_DRAW for t in tokens)
        assert any(t.effect_type == EffectType.CHANNEL_ORB for t in tokens)


def test_storm_draws_before_full_row_evoke_target_choice():
    enemies = (EnemyDefinition("storm-first", 5, 0),
               EnemyDefinition("storm-second", 5, 0))
    state = new_game(deck=(), cards=CARDS, enemies=enemies,
                     orb_slots=1, enemy_attack=0)
    state.hand = [STORM.key]
    state.draw_pile = ["BGStrike_B"]
    state.orbs = [LIGHTNING]

    powered = step(state, PlayCard(0))
    end_turn_passive = step(powered, EndTurn())
    assert legal_actions(end_turn_passive) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))

    pending = step(end_turn_passive, ChooseEnemyTarget(0))
    assert pending.hand == ["BGStrike_B"]
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))

    resolved = step(pending, ChooseEnemyTarget(1))
    assert [enemy.hp for enemy in resolved.enemy_members] == [4, 3]
    assert resolved.orbs == [LIGHTNING]


def test_storm_power_channels_on_each_later_turn():
    state = new_game(deck=(), cards=CARDS, orb_slots=3, enemy_attack=0)
    state.hand = [STORM.key]
    powered = step(state, PlayCard(0))

    second_turn = step(powered, EndTurn())
    third_turn = step(second_turn, EndTurn())

    assert second_turn.orbs == [LIGHTNING]
    assert third_turn.orbs == [LIGHTNING, LIGHTNING]
    assert third_turn.power_stacks[STORM_POWER.key] == 1
