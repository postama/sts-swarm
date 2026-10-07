from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.definitions import (CardDefinition, DamageKind, Effect, EffectType,
                                       PowerDefinition, Target, Trigger, TriggeredEffect)


POWER = PowerDefinition("on-exhaust-test", (), (
    TriggeredEffect(Trigger.CARD_EXHAUST, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ALL_ENEMIES,
               damage_kind=DamageKind.THORNS),
    ), scale_with_power_stacks=True),
))
APPLY = CardDefinition("apply", 0, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=POWER),), power=True)
EXHAUST = CardDefinition("exhaust", 0, (), exhaust=True)
ETHEREAL = CardDefinition("ethereal", 0, (), playable=False,
                          ethereal=True, purge_on_exhaust=True)


def test_power_triggers_per_exhaust_and_scales_with_stacks():
    cards = {card.key: card for card in (APPLY, EXHAUST, ETHEREAL)}
    state = new_game(deck=tuple(cards), cards=cards, hand_size=3,
                     enemy_hp=10, enemy_attack=0)
    applied = step(state, PlayCard(state.hand.index("apply")))
    assert applied.power_stacks == {POWER.key: 2}
    applied.enemy_block = 1
    exhausted = step(applied, PlayCard(applied.hand.index("exhaust")))
    assert (exhausted.enemy_hp, exhausted.enemy_block,
            exhausted.exhaust_pile) == (9, 0, ["exhaust"])
    ended = step(exhausted, EndTurn())
    assert ended.enemy_hp == 7
    assert ended.exhaust_pile == ["exhaust"]
    assert state.enemy_hp == 10


def test_power_exhaust_trigger_and_thorn_damage_are_model_inputs():
    tokens = mechanic_tokens(POWER)
    assert any(token.trigger == Trigger.CARD_EXHAUST for token in tokens)
    assert any(token.kind == 25 for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_ENEMIES
               and token.damage_kind == DamageKind.THORNS for token in tokens)
