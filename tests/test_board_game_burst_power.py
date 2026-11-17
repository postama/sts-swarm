from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, PlayCard, PotionDefinition,
                           ReplayCard, Target, Trigger, UsePotion, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, HOLOGRAM
from spire_rl.game.content.board_game.powers import BURST, POWERS


def test_burst_power_replays_next_skill_once():
    grant = PotionDefinition("test-burst", (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=BURST),
    ))
    state = new_game(deck=(), cards=CARDS, potions=(grant,), enemy_attack=0)
    state.hand = ["BGDefend_G"]
    pending = step(state, UsePotion(0))
    first = step(pending, PlayCard(0))
    assert (first.block, first.pending_skill_replay) == (1, "BGDefend_G")
    second = step(first, ReplayCard())
    assert (second.block, second.skill_replays) == (2, 0)
    assert BURST.key not in second.power_stacks


def test_burst_power_encoder_marks_skill_replay_and_expiry():
    assert POWERS[BURST.key] is BURST
    tokens = mechanic_tokens(BURST)
    assert any(t.effect_type == EffectType.GRANT_SKILL_REPLAY for t in tokens)
    assert any(t.trigger == Trigger.END_TURN for t in tokens)
    assert any(t.effect_type == EffectType.CLEAR_SKILL_REPLAY for t in tokens)


def test_burst_power_spends_one_stack_per_skill_and_clears_unused_at_turn_end():
    grant = PotionDefinition("test-burst-stacks", (
        Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=BURST),
    ))
    state = new_game(deck=(), cards=CARDS, potions=(grant,), enemy_attack=0)
    state.hand = ["BGDefend_G", "BGDefend_G"]
    pending = step(state, UsePotion(0))
    first = step(step(pending, PlayCard(0)), ReplayCard())
    assert (first.block, first.skill_replays) == (2, 1)
    assert BURST.key in first.power_stacks
    second = step(step(first, PlayCard(0)), ReplayCard())
    assert (second.block, second.skill_replays) == (4, 0)
    assert BURST.key not in second.power_stacks

    unused = step(pending, EndTurn())
    assert (unused.skill_replays, unused.power_stacks.get(BURST.key, 0)) == (0, 0)


def test_burst_hologram_copy_resolves_before_original_with_new_discard_choice():
    grant = PotionDefinition("test-burst-hologram", (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=BURST),
    ))
    state = new_game(deck=(HOLOGRAM.key, "BGStrike_B", "BGDefend_B"),
                     cards=CARDS, potions=(grant,), hand_size=3, enemy_attack=0)
    state.hand = [HOLOGRAM.key]
    state.discard_pile = ["BGStrike_B", "BGDefend_B"]
    powered = step(state, UsePotion(0))
    copy = step(powered, PlayCard(0, discard_index=1))
    assert copy.hand == ["BGDefend_B"]
    assert copy.discard_pile == ["BGStrike_B"]
    assert copy.exhaust_pile == []
    assert copy.pending_skill_replay == HOLOGRAM.key
    original = step(copy, ReplayCard(discard_index=0))
    assert original.hand == ["BGDefend_B", "BGStrike_B"]
    assert original.discard_pile == []
    assert original.exhaust_pile == [HOLOGRAM.key]
    assert original.block == 2
