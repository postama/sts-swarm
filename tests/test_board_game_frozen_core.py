import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Resource, Trigger, new_game, step
from spire_rl.game.content.board_game.relics import FROZEN_CORE, RELICS
from spire_rl.game.content.board_game.powers import METALLICIZE_2


def test_frozen_core_grants_block_each_end_turn():
    state = new_game(relics=(FROZEN_CORE,), enemy_attack=2)
    assert state.player_metallicize == 1
    assert state.power_stacks[METALLICIZE_2.key] == 1
    assert state.orbs == []
    after = step(state, EndTurn())
    assert after.player_hp == 29
    after = step(after, EndTurn())
    assert after.player_hp == 28


def test_frozen_core_end_turn_block_absorbs_one_damage():
    state = new_game(relics=(FROZEN_CORE,), enemy_attack=1)
    after = step(state, EndTurn())
    assert (after.player_hp, after.block) == (state.player_hp, 0)
    assert after.player_metallicize == 1


def test_frozen_core_encoder_links_combat_power_to_future_block():
    assert RELICS[FROZEN_CORE.key] is FROZEN_CORE
    tokens = mechanic_tokens(FROZEN_CORE)
    assert any(token.trigger == Trigger.COMBAT_START for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_POWER
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.entity_type == 6 for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_METALLICIZE
               and token.resource == Resource.PLAYER_BLOCK
               and token.amount == math.log1p(1) for token in tokens)
