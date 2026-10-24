from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PowerDefinition, Target, Trigger
from spire_rl.game.content.board_game.powers import COMBUST, POWERS
from spire_rl.game.definitions import DamageKind


def test_combust_power_matches_clickable_source():
    assert POWERS[COMBUST.key] is COMBUST
    assert isinstance(COMBUST, PowerDefinition)
    assert COMBUST.active_uses_per_turn == 1
    assert COMBUST.auto_activate_at_end_turn
    assert COMBUST.active_scales_with_stacks
    assert COMBUST.active_effects[0].type == EffectType.DEAL_DAMAGE
    assert COMBUST.active_effects[0].target == Target.CHOSEN_ENEMY_ROW
    assert COMBUST.active_effects[0].damage_kind == DamageKind.THORNS
    assert all(effect.type != EffectType.LOSE_HP for effect in COMBUST.active_effects)
    assert any(token.trigger == Trigger.POWER_ACTIVATE
               for token in mechanic_tokens(COMBUST))
    assert any(token.kind == 300 for token in mechanic_tokens(COMBUST))
