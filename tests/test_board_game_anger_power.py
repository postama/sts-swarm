from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect,
                           EffectType, EnemyDefinition, PlayCard, Target,
                           Trigger, new_game, step)
from spire_rl.game.content.board_game.powers import ANGER, POWERS
from spire_rl.game.definitions import DamageKind


def test_anger_power_damages_player_for_skill_use():
    skill = CardDefinition("block_skill", 0, (
        Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
    ), card_kind=CardKind.SKILL)
    enemy = EnemyDefinition("angry", hp=10, attack=0, prebattle_effects=(
        Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=ANGER),
    ))
    state = new_game(deck=(skill.key,), cards={skill.key: skill},
                     hand_size=1, enemy=enemy)
    state = step(state, PlayCard(0))
    assert (state.player_hp, state.block) == (30, 1)


def test_anger_power_encodes_skill_trigger_and_thorns_damage():
    assert POWERS[ANGER.key] is ANGER
    tokens = mechanic_tokens(ANGER)
    assert any(token.trigger == Trigger.SKILL_CARD_PLAYED for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.PLAYER
               and token.damage_kind == DamageKind.THORNS for token in tokens)
