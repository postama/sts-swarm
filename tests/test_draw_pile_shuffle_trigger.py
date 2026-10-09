from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType,
                           PotionDefinition, PowerDefinition, Target, Trigger,
                           TriggeredEffect, UsePotion, new_game, step)
from spire_rl.game.definitions import DamageKind
from spire_rl.game.engine import _resolve


POWER = PowerDefinition("shuffle-damage", (), (
    TriggeredEffect(Trigger.DRAW_PILE_SHUFFLED, 1.0,
                    (Effect(EffectType.DEAL_DAMAGE, 2, Target.ALL_ENEMIES,
                            damage_kind=DamageKind.THORNS),),
                    scale_with_power_stacks=True),
))
DRAW = PotionDefinition("draw", (Effect(EffectType.DRAW_CARDS, 1, Target.SELF),))
CARD = CardDefinition("drawn", 0, ())


def test_discard_reshuffle_triggers_thorns_damage_before_card_is_drawn():
    state = new_game(deck=(), cards={CARD.key: CARD}, potions=(DRAW,),
                     enemy_hp=10, enemy_attack=0)
    state.discard_pile = [CARD.key]
    state.enemy_block = 1
    state.enemy_vulnerable = 1
    state.player_strength = 3
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER))
    after = step(state, UsePotion(0))
    assert (after.enemy_hp, after.enemy_block, after.hand) == (9, 0, [CARD.key])
    assert after.enemy_vulnerable == 1
    assert state.enemy_hp == 10
    assert state.discard_pile == [CARD.key]


def test_drawing_without_reshuffle_does_not_fire_shuffle_trigger():
    state = new_game(deck=(), cards={CARD.key: CARD}, potions=(DRAW,),
                     enemy_hp=10, enemy_attack=0)
    state.draw_pile = [CARD.key]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER))
    after = step(state, UsePotion(0))
    assert (after.enemy_hp, after.hand) == (10, [CARD.key])


def test_shuffle_trigger_is_typed_model_input():
    tokens = mechanic_tokens(POWER)
    assert any(token.trigger == Trigger.DRAW_PILE_SHUFFLED for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE and
               token.damage_kind == DamageKind.THORNS for token in tokens)
    assert SemanticEntityEncoder()(POWER).shape == (64,)
