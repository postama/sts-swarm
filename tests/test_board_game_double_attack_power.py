from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseScryDiscards, Effect, EffectType, EndTurn,
                           EnemyDefinition, PlayCard, PotionDefinition, ReplayCard,
                           RelicDefinition, Target, Trigger, TriggeredEffect, UsePotion,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, JUST_LUCKY, STRIKE_WATCHER
from spire_rl.game.content.board_game.powers import DOUBLE_ATTACK, POWERS


def test_double_attack_power_stacks_and_spends_one_per_attack():
    apply = PotionDefinition("test-apply-two", (
        Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=DOUBLE_ATTACK),
    ))
    state = new_game(deck=(), cards=CARDS, potions=(apply,), enemy_hp=10)
    state.hand = ["BGStrike_R", "BGStrike_R"]
    pending = step(state, UsePotion(0))
    assert pending.attack_replays == pending.power_stacks[DOUBLE_ATTACK.key] == 2
    first = step(pending, PlayCard(0))
    assert (first.enemy_hp, first.attack_replays) == (8, 1)
    second = step(first, PlayCard(0))
    assert (second.enemy_hp, second.attack_replays) == (6, 0)
    assert DOUBLE_ATTACK.key not in second.power_stacks


def test_double_attack_power_clears_when_turn_ends():
    apply = PotionDefinition("test-apply-one", (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=DOUBLE_ATTACK),
    ))
    pending = step(new_game(deck=(), potions=(apply,), enemy_attack=0), UsePotion(0))
    expired = step(pending, EndTurn())
    assert expired.attack_replays == 0
    assert DOUBLE_ATTACK.key not in expired.power_stacks


def test_double_attack_power_encoder_links_replay_to_turn_end():
    assert POWERS[DOUBLE_ATTACK.key] is DOUBLE_ATTACK
    tokens = mechanic_tokens(DOUBLE_ATTACK)
    assert any(t.effect_type == EffectType.GRANT_ATTACK_REPLAY for t in tokens)
    assert any(t.trigger == Trigger.END_TURN for t in tokens)
    assert any(t.effect_type == EffectType.CLEAR_ATTACK_REPLAY for t in tokens)


def test_double_attack_copy_and_original_can_choose_different_enemies():
    grant = PotionDefinition("test-replay-targets", (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=DOUBLE_ATTACK),
    ))
    state = new_game(deck=(), cards=CARDS, potions=(grant,),
                     enemies=(EnemyDefinition("first", 5, 0),
                              EnemyDefinition("second", 5, 0)))
    state.hand = ["BGStrike_R"]
    powered = step(state, UsePotion(0))
    choice = PlayCard(0, enemy_index=0)
    assert choice in legal_actions(powered)
    copy = step(powered, choice)
    assert [member.hp for member in copy.enemy_members] == [4, 5]
    assert ReplayCard(enemy_index=1) in legal_actions(copy)
    played = step(copy, ReplayCard(enemy_index=1))
    assert [member.hp for member in played.enemy_members] == [4, 4]


def test_double_attack_copy_resolves_before_original():
    grant = PotionDefinition("test-replay-order", (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=DOUBLE_ATTACK),
    ))
    reward = RelicDefinition("strength-on-kill", (
        TriggeredEffect(Trigger.ENEMY_DEFEATED, 1.0, (
            Effect(EffectType.GAIN_STRENGTH, 1, Target.SELF),
        )),
    ))
    state = new_game(deck=(), cards=CARDS, potions=(grant,), relics=(reward,),
                     enemies=(EnemyDefinition("survivor", 5, 0),
                              EnemyDefinition("copy-victim", 1, 0)))
    state.hand = ["BGStrike_R"]
    powered = step(state, UsePotion(0))
    copy = step(powered, PlayCard(0, enemy_index=1))
    assert (copy.enemy_hp, copy.enemy_members[1].hp) == (5, 0)
    assert copy.player_strength == 1
    assert legal_actions(copy) == (ReplayCard(enemy_index=0),)
    played = step(copy, ReplayCard(enemy_index=0))
    assert (played.enemy_hp, played.enemy_members[1].hp) == (3, 0)
    assert played.player_strength == 1


def test_double_attack_keeps_copy_and_original_targets_across_scry_choices():
    grant = PotionDefinition("test-replay-scry", (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=DOUBLE_ATTACK),
    ))
    state = new_game(deck=(), cards=CARDS, potions=(grant,),
                     enemies=(EnemyDefinition("first-scry", 5, 0),
                              EnemyDefinition("second-scry", 5, 0)))
    state.hand = [JUST_LUCKY.key]
    state.draw_pile = [STRIKE_WATCHER.key, STRIKE_WATCHER.key]
    state.enemy_roll = 1
    state.enemy_members[1].roll = 1
    powered = step(state, UsePotion(0))
    pending = step(powered, PlayCard(0, enemy_index=0))
    assert pending.pending_scry_cards
    after_copy = step(pending, ChooseScryDiscards())
    assert after_copy.pending_attack_replay is not None
    pending_original = step(after_copy, ReplayCard(enemy_index=1))
    assert pending_original.pending_scry_cards
    finished = step(pending_original, ChooseScryDiscards())
    assert (finished.enemy_hp, finished.enemy_members[1].hp) == (4, 4)
