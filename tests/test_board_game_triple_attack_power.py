from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EnemyDefinition, PlayCard,
                           PotionDefinition, Target, Trigger, UsePotion,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.powers import (DOUBLE_ATTACK, POWERS,
                                                     TRIPLE_ATTACK)


def test_triple_attack_power_beats_double_attack_for_first_attack():
    grant = PotionDefinition("test-grant-both", (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=DOUBLE_ATTACK),
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=TRIPLE_ATTACK),
    ))
    state = new_game(deck=(), cards=CARDS, potions=(grant,), enemy_hp=10)
    state.hand = ["BGStrike_R", "BGStrike_R"]
    pending = step(state, UsePotion(0))
    first = step(pending, PlayCard(0))
    second = step(first, PlayCard(0))
    assert (first.enemy_hp, first.triple_attack_replays, first.attack_replays) == (7, 0, 1)
    assert (second.enemy_hp, second.attack_replays) == (5, 0)


def test_triple_attack_power_encoder_marks_timed_three_plays():
    assert POWERS[TRIPLE_ATTACK.key] is TRIPLE_ATTACK
    tokens = mechanic_tokens(TRIPLE_ATTACK)
    assert any(t.effect_type == EffectType.GRANT_ATTACK_TRIPLE for t in tokens)
    assert any(t.trigger == Trigger.END_TURN for t in tokens)
    assert any(t.effect_type == EffectType.CLEAR_ATTACK_TRIPLE for t in tokens)


def test_triple_attack_copies_can_target_separate_enemies():
    grant = PotionDefinition("test-triple-targets", (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=TRIPLE_ATTACK),
    ))
    state = new_game(deck=(), cards=CARDS, potions=(grant,),
                     enemies=(EnemyDefinition("first", 5, 0),
                              EnemyDefinition("second", 5, 0)))
    state.hand = ["BGStrike_R"]
    powered = step(state, UsePotion(0))
    choice = PlayCard(0, enemy_index=0, replay_enemy_indices=(1, 1))
    assert choice in legal_actions(powered)
    played = step(powered, choice)
    assert played.enemy_hp == 4
    assert played.enemy_members[1].hp == 3
