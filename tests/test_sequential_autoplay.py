"""A stacked active power draws and plays each card before drawing the next."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseAutoplayOrder, ContinueAutoplay,
                           Effect, EffectType, EndTurn, EnemyDefinition, PlayQueuedCard,
                           PowerDefinition, ResolvePendingEndTurn, Resource,
                           Target, UsePower, legal_actions, new_game, step)


TOPPER = CardDefinition("test_topper", 0, (
    Effect(EffectType.MOVE_CHOSEN_DISCARD_TO_DRAW_TOP, 1, Target.SELF),))
ATTACK = CardDefinition("test_attack", 1, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),))
BLOCK = CardDefinition("test_block", 1, (
    Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),))
CARDS = {card.key: card for card in (TOPPER, ATTACK, BLOCK)}
POWER = PowerDefinition("test_sequential_power", (), active_effects=(
    Effect(EffectType.DRAW_AND_QUEUE_PLAY, 1, Target.SELF,
           sequential_queued_play=True),), active_uses_per_turn=1,
    active_scales_with_stacks=True, auto_activate_at_end_turn=True)


def test_stacks_play_each_draw_before_the_next_draw():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20,
                     enemy_attack=0)
    state.player_power_definitions[POWER.key] = POWER
    state.power_stacks[POWER.key] = 2
    state.hand = []
    state.draw_pile = [ATTACK.key, TOPPER.key]
    state.discard_pile = [BLOCK.key]
    pending = step(state, UsePower(POWER.key))
    assert pending.pending_autoplay_cards == (TOPPER.key,)
    assert pending.autoplay_chain_remaining == 1
    chosen = step(pending, ChooseAutoplayOrder((0,)))
    played = step(chosen, PlayQueuedCard(discard_index=0))
    assert played.draw_pile == [ATTACK.key, BLOCK.key]
    assert legal_actions(played) == (ContinueAutoplay(),)
    next_draw = step(played, ContinueAutoplay())
    assert next_draw.pending_autoplay_cards == (BLOCK.key,)
    final = step(step(next_draw, ChooseAutoplayOrder((0,))), PlayQueuedCard())
    assert final.block == 3
    assert final.enemy_hp == 20
    assert final.draw_pile == [ATTACK.key]
    assert final.power_uses_this_turn[POWER.key] == 1


def test_unused_power_auto_activates_before_end_turn_events():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20,
                     enemy_attack=2)
    state.player_power_definitions[POWER.key] = POWER
    state.power_stacks[POWER.key] = 1
    state.hand = []
    state.draw_pile = [ATTACK.key]
    pending = step(state, EndTurn())
    assert pending.player_hp == state.player_hp
    assert pending.pending_end_turn_after_autoplay
    chosen = step(pending, ChooseAutoplayOrder((0,)))
    played = step(chosen, PlayQueuedCard())
    assert played.enemy_hp == 18
    assert legal_actions(played) == (ResolvePendingEndTurn(),)
    ended = step(played, ResolvePendingEndTurn())
    assert ended.turn == state.turn + 1
    assert ended.player_hp == state.player_hp - 2


def test_sequential_autoplay_is_visible_in_power_mechanics():
    tokens = mechanic_tokens(POWER)
    assert any(token.kind == 102 and token.resource == Resource.DRAW_PILE_CARDS
               for token in tokens)
    assert any(token.effect_type == EffectType.DRAW_AND_QUEUE_PLAY for token in tokens)


def test_queued_attack_offers_its_optional_second_enemy():
    card = CardDefinition("queued-two-targets", 1, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
        Effect(EffectType.DEAL_DAMAGE, 2, Target.OTHER_ENEMY),
    ))
    enemies = (EnemyDefinition("first", 6, 0), EnemyDefinition("second", 6, 0))
    state = new_game(deck=(), cards={card.key: card}, enemies=enemies)
    state.player_power_definitions[POWER.key] = POWER
    state.power_stacks[POWER.key] = 1
    state.draw_pile = [card.key]

    pending = step(state, UsePower(POWER.key))
    chosen = step(pending, ChooseAutoplayOrder((0,)))
    assert set(legal_actions(chosen)) == {
        PlayQueuedCard(enemy_index=0), PlayQueuedCard(enemy_index=1),
        PlayQueuedCard(enemy_index=0, other_enemy_index=1),
        PlayQueuedCard(enemy_index=1, other_enemy_index=0),
    }
    used = step(chosen, PlayQueuedCard(enemy_index=1, other_enemy_index=0))
    assert [enemy.hp for enemy in used.enemy_members] == [4, 4]
    assert used.energy == state.energy
