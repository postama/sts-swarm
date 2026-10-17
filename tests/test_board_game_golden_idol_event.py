"""Golden Idol grants a relic before its one normal boulder damage."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind, claim_event_relic,
                           choose_event_option, enter_room, new_run, start_event)
from spire_rl.game.content.board_game.events import EVENTS, GOLDEN_IDOL
from spire_rl.game.content.board_game.relics import OLD_COIN


def _started(*, block=0):
    return start_event(enter_room(new_run(
        (), {}, player_hp=10, player_block=block,
        relic_deck=(OLD_COIN.key,), relic_catalog={OLD_COIN.key: OLD_COIN}),
        RoomKind.EVENT), GOLDEN_IDOL)


def test_take_reveals_relic_then_applies_damage_after_equip():
    revealed = choose_event_option(_started(), "take")
    assert revealed.pending_event_relic_key == OLD_COIN.key
    assert revealed.player_hp == 10 and revealed.gold == 0
    claimed = claim_event_relic(revealed)
    assert claimed.relics == (OLD_COIN,)
    assert claimed.gold == 10 and claimed.player_hp == 9
    assert claimed.pending_event_relic_key is None


def test_existing_block_absorbs_boulder_damage_and_leave_does_nothing():
    blocked = claim_event_relic(choose_event_option(_started(block=1), "take"))
    assert blocked.player_hp == 10 and blocked.player_block == 0
    left = choose_event_option(_started(block=1), "leave")
    assert left.player_hp == 10 and left.player_block == 1
    assert left.relics == ()


def test_catalog_and_encoder_show_relic_then_normal_damage():
    assert EVENTS[GOLDEN_IDOL.key] is GOLDEN_IDOL
    tokens = mechanic_tokens(GOLDEN_IDOL)
    assert sum(token.kind == 190 for token in tokens) == 2
    effects = [token for token in tokens if token.effect_type in (
        EffectType.GAIN_RANDOM_RELIC, EffectType.TAKE_NORMAL_DAMAGE)]
    assert effects[0].effect_type == EffectType.GAIN_RANDOM_RELIC
    assert effects[0].resource == Resource.OWNED_RELICS
    assert any(token.effect_type == EffectType.TAKE_NORMAL_DAMAGE
               and token.resource == Resource.PLAYER_HP for token in effects)
    assert any(token.effect_type == EffectType.TAKE_NORMAL_DAMAGE
               and token.resource == Resource.PLAYER_BLOCK for token in effects)
