import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Effect, EffectType, Target, UsePotion, new_game, step
from spire_rl.game.content.board_game.orbs import LIGHTNING
from spire_rl.game.definitions import DamageKind, OrbDefinition, PotionDefinition
from spire_rl.game.engine import _resolve_orb_effects


NORMAL = PotionDefinition("normal", (Effect(EffectType.DEAL_DAMAGE, 2, Target.ALL_ENEMIES),))
THORNS = PotionDefinition("thorns", (Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY,
                                          damage_kind=DamageKind.THORNS),))


def test_normal_potion_damage_uses_vulnerable_without_player_strength_or_weak():
    state = new_game(enemy_hp=10, potions=(NORMAL,))
    state.enemy_vulnerable = 1
    state.player_strength = 2
    state.player_weak = 1
    after = step(state, UsePotion(0))
    assert (after.enemy_hp, after.enemy_vulnerable, after.player_weak) == (6, 1, 1)


def test_thorns_potion_and_lightning_ignore_vulnerable():
    state = new_game(enemy_hp=10, potions=(THORNS,))
    state.enemy_vulnerable = 1
    after = step(state, UsePotion(0))
    assert after.enemy_hp == 8
    _resolve_orb_effects(after, LIGHTNING, evoke=False)
    assert after.enemy_hp == 7
    assert after.enemy_vulnerable == 1


def test_damage_kind_is_encoded_and_only_used_for_damage():
    normal = mechanic_tokens(NORMAL)
    thorns = mechanic_tokens(THORNS)
    assert any(token.damage_kind == DamageKind.NORMAL for token in normal)
    assert any(token.damage_kind == DamageKind.THORNS for token in thorns)
    implicit_orb = OrbDefinition("implicit-thorns", (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),), ())
    assert any(token.damage_kind == DamageKind.THORNS
               for token in mechanic_tokens(implicit_orb) if token.effect_type == EffectType.DEAL_DAMAGE)
    with pytest.raises(ValueError):
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF,
               damage_kind=DamageKind.THORNS)
