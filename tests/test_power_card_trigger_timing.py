"""Card-play triggers resolve after the Power card's printed effects."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, PlayCard,
                           PowerDefinition, RelicDefinition, Target, Trigger,
                           TriggeredEffect, new_game, step)


ON_BLOCK = PowerDefinition("test-on-block", (), (
    TriggeredEffect(Trigger.PLAYER_BLOCK_GAINED, 1.0, (
        Effect(EffectType.GAIN_ENERGY, 1, Target.SELF),
    )),
))
POWER_CARD = CardDefinition("test-install-on-block", 1, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=ON_BLOCK),
), power=True)
ON_POWER = RelicDefinition("test-on-power", (
    TriggeredEffect(Trigger.POWER_CARD_PLAYED, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    )),
))
SKILL = CardDefinition("test-double-block", 0, (
    Effect(EffectType.DOUBLE_BLOCK, 0, Target.SELF),
), card_kind=CardKind.SKILL)
ON_SKILL = RelicDefinition("test-on-skill", (
    TriggeredEffect(Trigger.SKILL_CARD_PLAYED, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    )),
))


def test_power_card_finishes_before_its_play_trigger_grants_block():
    state = new_game(deck=(), cards={POWER_CARD.key: POWER_CARD},
                     relics=(ON_POWER,), enemy_attack=0)
    state.hand = [POWER_CARD.key]
    played = step(state, PlayCard(0))
    assert played.power_stacks[ON_BLOCK.key] == 1
    assert played.block == 1
    assert played.energy == state.energy
    assert played.power_cards_played_this_turn == 1


def test_power_play_chain_is_structured_in_model_inputs():
    assert any(token.effect_type == EffectType.APPLY_POWER
               for token in mechanic_tokens(POWER_CARD))
    assert any(token.trigger == Trigger.POWER_CARD_PLAYED
               for token in mechanic_tokens(ON_POWER))
    assert any(token.trigger == Trigger.PLAYER_BLOCK_GAINED
               for token in mechanic_tokens(ON_BLOCK))


def test_skill_play_trigger_follows_skill_effects():
    state = new_game(deck=(), cards={SKILL.key: SKILL}, relics=(ON_SKILL,),
                     enemy_attack=0)
    state.hand = [SKILL.key]
    played = step(state, PlayCard(0))
    assert played.block == 1
    assert any(token.trigger == Trigger.SKILL_CARD_PLAYED
               for token in mechanic_tokens(ON_SKILL))
