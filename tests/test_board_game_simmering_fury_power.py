from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Effect, EffectType, Stance, Target, new_game
from spire_rl.game.content.board_game.powers import POWERS, SIMMERING_FURY
from spire_rl.game.definitions import DamageKind
from spire_rl.game.engine import _resolve


def test_simmering_fury_stacks_increase_normal_damage_only_in_wrath():
    state = new_game(deck=(), enemy_hp=12, enemy_attack=0)
    _resolve(state, Effect(EffectType.APPLY_POWER, 2, Target.SELF,
                           power=SIMMERING_FURY))
    state.stance = Stance.WRATH
    state.enemy_block = 2
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY))
    assert (state.enemy_hp, state.enemy_block) == (9, 0)
    _resolve(state, Effect(EffectType.CHANGE_STANCE, 0, Target.SELF,
                           stance=Stance.CALM))
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY))
    assert state.enemy_hp == 7


def test_simmering_fury_power_encodes_wrath_damage_scaling():
    assert POWERS[SIMMERING_FURY.key] is SIMMERING_FURY
    tokens = mechanic_tokens(SIMMERING_FURY)
    assert any(token.kind == 81 and token.effect_type == EffectType.DEAL_DAMAGE
               and token.stance == Stance.WRATH
               and token.damage_kind == DamageKind.NORMAL for token in tokens)
    assert any(token.kind == 25 for token in tokens)


def test_simmering_fury_does_not_boost_thorns_damage_in_wrath():
    state = new_game(deck=(), enemy_hp=12, enemy_attack=0)
    _resolve(state, Effect(EffectType.APPLY_POWER, 2, Target.SELF,
                           power=SIMMERING_FURY))
    state.stance = Stance.WRATH

    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY,
                           damage_kind=DamageKind.THORNS))

    assert state.enemy_hp == 10
