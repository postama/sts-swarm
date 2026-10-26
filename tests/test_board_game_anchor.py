import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, Resource, Target, Trigger,
                           new_game, new_run, pay_relic, step)
from spire_rl.game.content.board_game.relics import ANCHOR


def test_anchor_source_trade_price_is_six_gold():
    assert ANCHOR.price == 6


def test_anchor_grants_two_block_only_at_combat_start():
    state = new_game(deck=("strike",), hand_size=1, relics=(ANCHOR,), enemy_attack=1)
    assert state.block == 2
    state = step(state, EndTurn())
    assert (state.player_hp, state.block) == (30, 0)


def test_anchor_can_be_given_as_event_payment():
    run = new_run((), {}, player_hp=10, relics=(ANCHOR,))
    paid = pay_relic(run, 0)
    assert paid.relics == ()
    assert run.relics == (ANCHOR,)
    assert any(token.kind == 146 and token.resource == Resource.OWNED_RELICS
               for token in mechanic_tokens(ANCHOR))


def test_anchor_block_absorbs_two_of_three_incoming_damage():
    state = new_game(deck=(), relics=(ANCHOR,), enemy_attack=3)
    assert (state.player_hp, state.block) == (30, 2)
    after = step(state, EndTurn())
    assert (after.player_hp, after.block) == (29, 0)
    tokens = mechanic_tokens(ANCHOR)
    assert any(token.trigger == Trigger.COMBAT_START for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_BLOCK
               and token.target == Target.SELF
               and token.amount == math.log1p(2) for token in tokens)
