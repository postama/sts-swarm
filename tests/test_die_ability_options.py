import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CopyDieAbility, Effect, EffectType, IllegalAction,
                           PotionDefinition, RelicDefinition, Target, Trigger,
                           UsePotion, legal_actions, new_game, step)
from spire_rl.game.content.board_game.powers import (TRIGGER_ANY_DIE_ABILITY,
                                                     TRIGGER_TWO_DIE_ABILITY)


CHOOSE = RelicDefinition("choose", (), die_ability_options=(
    (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),),
    (Effect(EffectType.GAIN_ENERGY, 1, Target.SELF),),
), die_two_ability_effects=(Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),),
    die_two_compatible=True)
ANY = PotionDefinition("grant-any", (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=TRIGGER_ANY_DIE_ABILITY),
))
TWO = PotionDefinition("grant-two", (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=TRIGGER_TWO_DIE_ABILITY),
))
BOTH = PotionDefinition("grant-both", ANY.effects + TWO.effects)


def test_wildcard_copy_exposes_distinct_effect_options():
    state = new_game(deck=(), relics=(CHOOSE,), potions=(ANY,))
    pending = step(state, UsePotion(0))
    assert CopyDieAbility(0, 0) in legal_actions(pending)
    assert CopyDieAbility(0, 1) in legal_actions(pending)
    block = step(pending, CopyDieAbility(0, 0))
    energy = step(pending, CopyDieAbility(0, 1))
    assert (block.block, block.energy) == (2, pending.energy)
    assert (energy.block, energy.energy) == (0, pending.energy + 1)
    assert pending.die_copy_any == 1


def test_two_copy_uses_fixed_effect_even_when_wildcard_is_also_available():
    state = new_game(deck=(), relics=(CHOOSE,), potions=(BOTH,))
    pending = step(state, UsePotion(0))
    assert CopyDieAbility(0, 0) in legal_actions(pending)
    assert CopyDieAbility(0, 1) not in legal_actions(pending)
    with pytest.raises(IllegalAction):
        step(pending, CopyDieAbility(0, 1))
    copied = step(pending, CopyDieAbility(0, 0))
    assert copied.block == 2
    assert copied.die_copy_two == 0
    assert copied.die_copy_any == 1


def test_option_groups_and_two_effect_are_encoded():
    tokens = mechanic_tokens(CHOOSE)
    assert sum(t.kind == 31 for t in tokens) == 2
    assert any(t.trigger == Trigger.DIE_COPY_TWO_USED for t in tokens)
    assert sum(t.effect_type == EffectType.GAIN_BLOCK for t in tokens) == 2
    assert SemanticEntityEncoder()(CHOOSE).shape == (64,)
    with pytest.raises(ValueError, match="not both"):
        RelicDefinition("invalid", (), die_ability_effects=(
            Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
        ), die_ability_options=((Effect(EffectType.GAIN_ENERGY, 1, Target.SELF),),))
