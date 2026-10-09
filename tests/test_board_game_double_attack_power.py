from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, PlayCard,
                           PotionDefinition, Target, Trigger, UsePotion,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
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
