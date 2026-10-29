import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           PowerDefinition, Resource, Target, new_game, step)


MINION = PowerDefinition("test-minion", (), is_minion=True)
ATTACK = CardDefinition("kill-strength-reward", 1, (
    Effect(EffectType.DEAL_DAMAGE, 5, Target.ENEMY),
    Effect(EffectType.GAIN_STRENGTH, 2, Target.SELF,
           requires_previous_damage_kill=True, excludes_minion=True),
))
OTHER_KILL = CardDefinition("other-kill", 1, (
    Effect(EffectType.DEFEAT_SELF, 0, Target.ENEMY),
    Effect(EffectType.DEAL_DAMAGE, 5, Target.ENEMY),
    Effect(EffectType.GAIN_STRENGTH, 2, Target.SELF,
           requires_previous_damage_kill=True, excludes_minion=True),
))


@pytest.mark.parametrize("hp,block,minion,strength", [
    (5, 0, False, 2), (6, 0, False, 0), (5, 1, False, 0),
    (5, 0, True, 0),
])
def test_strength_requires_own_damage_kill_and_non_minion(hp, block, minion, strength):
    state = new_game(deck=(), cards={ATTACK.key: ATTACK},
                     enemy_hp=hp, enemy_attack=0)
    state.hand = [ATTACK.key]
    state.enemy_block = block
    if minion:
        state.enemy_power_stacks[MINION.key] = 1
        state.enemy_power_definitions[MINION.key] = MINION
    assert step(state, PlayCard(0)).player_strength == strength


def test_reward_does_not_follow_some_other_effects_kill():
    state = new_game(deck=(), cards={OTHER_KILL.key: OTHER_KILL},
                     enemy_hp=5, enemy_attack=0)
    state.hand = [OTHER_KILL.key]
    assert step(state, PlayCard(0)).player_strength == 0


def test_damage_kill_and_minion_conditions_are_encoded():
    tokens = mechanic_tokens(ATTACK)
    assert any(t.effect_type == EffectType.GAIN_STRENGTH and
               t.resource == Resource.PLAYER_STRENGTH and t.enemy_defeat_condition
               for t in tokens)
    assert any(t.kind == 64 and t.resource == Resource.ENEMY_HP for t in tokens)
    assert any(t.kind == 65 for t in tokens)
    assert any(t.kind == 66 for t in mechanic_tokens(MINION))
    with pytest.raises(ValueError, match="damage kill reward"):
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF,
               requires_previous_damage_kill=True)
