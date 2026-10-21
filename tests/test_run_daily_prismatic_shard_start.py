"""Rulebook v2.30 p21: Prismatic Shard begins in the player's relic area."""

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (DailyModifier, EffectType, Resource, RunMode,
                           finish_neow_daily_blessing, new_run,
                           start_neow_daily_blessing)
from spire_rl.game.content.board_game.relics import PRISMATIC_SHARD as RELIC
from spire_rl.game.daily_modifiers import PRISMATIC_SHARD


def test_daily_prismatic_shard_equips_before_the_run():
    state = new_run((), {}, player_hp=10, orb_slots=0, run_mode=RunMode.DAILY,
                    daily_modifiers=frozenset({DailyModifier.PRISMATIC_SHARD}))
    started = start_neow_daily_blessing(state)
    assert started.relics == (RELIC,)
    assert started.orb_slots == 2
    assert state.relics == ()
    assert finish_neow_daily_blessing(started).neow_daily_blessing_resolved


def test_daily_prismatic_shard_encodes_relic_acquisition_and_orb_capacity():
    tokens = mechanic_tokens(PRISMATIC_SHARD)
    assert any(token.effect_type == EffectType.GAIN_SPECIFIC_RELIC
               and token.resource == Resource.OWNED_RELICS for token in tokens)
    assert any(token.effect_type == EffectType.ENSURE_MIN_ORB_SLOTS
               and token.resource == Resource.ORB_SLOTS for token in tokens)
    assert SemanticEntityEncoder()(PRISMATIC_SHARD).shape == (64,)
