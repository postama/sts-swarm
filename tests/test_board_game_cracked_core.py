import math

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Resource, Trigger, new_game, step
from spire_rl.game.content.board_game.orbs import LIGHTNING
from spire_rl.game.content.board_game.relics import CRACKED_CORE, RELICS
from spire_rl.game.definitions import DamageKind


def test_cracked_core_channels_before_first_turn_and_lightning_triggers_at_end():
    assert RELICS[CRACKED_CORE.key] is CRACKED_CORE
    state = new_game(deck=("strike",), hand_size=1, relics=(CRACKED_CORE,), enemy_attack=0)
    assert state.orbs == [LIGHTNING]
    assert state.enemy_hp == state.enemy_max_hp
    next_turn = step(state, EndTurn())
    assert next_turn.enemy_hp == state.enemy_hp - 1
    assert next_turn.orbs == [LIGHTNING]
    following_turn = step(next_turn, EndTurn())
    assert following_turn.enemy_hp == state.enemy_hp - 2
    assert following_turn.orbs == [LIGHTNING]


def test_cracked_core_encoder_includes_prebattle_channel_and_orb_behavior():
    tokens = mechanic_tokens(CRACKED_CORE)
    assert any(token.trigger == Trigger.PRE_BATTLE for token in tokens)
    assert any(token.effect_type == EffectType.CHANNEL_ORB
               and token.resource == Resource.ORBS_IN_PLAY
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.entity_type == 5 for token in tokens)
    assert any(token.trigger == Trigger.ORB_PASSIVE for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.resource == Resource.ENEMY_HP
               and token.damage_kind == DamageKind.THORNS
               and token.amount == math.log1p(1) for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(CRACKED_CORE).shape == (16,)
