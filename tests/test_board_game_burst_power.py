from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, PlayCard, PotionDefinition,
                           ReplayCard, Target, Trigger, UsePotion, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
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
