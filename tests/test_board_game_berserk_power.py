from spire_rl.encoding import SemanticEntityEncoder
from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game.content.board_game.powers import BERSERK, POWERS
from spire_rl.game.definitions import DamageKind, EffectType, Target, Trigger


def test_berserk_power_is_registered_with_exact_exhaust_trigger():
    assert POWERS[BERSERK.key] is BERSERK
    assert not BERSERK.stack_effects
    trigger, = BERSERK.triggered_effects
    assert trigger.trigger == Trigger.CARD_EXHAUST
    assert trigger.scale_with_power_stacks
    effect, = trigger.effects
    assert (effect.type, effect.amount, effect.target, effect.damage_kind) == (
        EffectType.DEAL_DAMAGE, 1, Target.CHOSEN_ENEMY_ROW, DamageKind.THORNS)


def test_berserk_power_encoder_preserves_damage_and_timing():
    tokens = mechanic_tokens(BERSERK)
    assert any(token.trigger == Trigger.CARD_EXHAUST for token in tokens)
    assert any(token.kind == 25 for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.damage_kind == DamageKind.THORNS for token in tokens)
    assert any(token.kind == 300 for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(BERSERK).shape == (16,)
