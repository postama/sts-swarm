from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType,
                           EnemyDefinition, PlayCard, PowerDefinition, Target,
                           Trigger, TriggeredEffect, new_game, step)


ANGER = PowerDefinition("test_anger", (), (
    TriggeredEffect(Trigger.SKILL_CARD_PLAYED, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
    ), scale_with_power_stacks=True),
))
SKILL = CardDefinition("test_skill", 0, (
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
), card_kind=CardKind.SKILL)
ATTACK = CardDefinition("test_attack", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
), card_kind=CardKind.ATTACK)


def test_enemy_power_reacts_after_skill_block_is_gained():
    enemy = EnemyDefinition("anger_enemy", hp=10, attack=0, prebattle_effects=(
        Effect(EffectType.APPLY_POWER, 2, Target.ENEMY, power=ANGER),
    ))
    state = new_game(deck=(SKILL.key, ATTACK.key),
                     cards={SKILL.key: SKILL, ATTACK.key: ATTACK},
                     hand_size=2, enemy=enemy)
    skill = step(state, PlayCard(state.hand.index(SKILL.key)))
    assert (skill.player_hp, skill.block, skill.enemy_power_stacks) == (
        29, 0, {ANGER.key: 2})
    attack = step(skill, PlayCard(skill.hand.index(ATTACK.key)))
    assert (attack.player_hp, attack.enemy_hp) == (29, 9)
    assert state.player_hp == 30
    tokens = mechanic_tokens(enemy)
    assert any(token.trigger == Trigger.SKILL_CARD_PLAYED for token in tokens)
