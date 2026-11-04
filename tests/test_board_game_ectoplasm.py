from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, PlayCard, Resource, Trigger,
                           claim_gold_reward, equip_relic, new_game, new_run,
                           step)
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_RED
from spire_rl.game.content.board_game.relics import (ECTOPLASM, GOLDEN_IDOL,
                                                     RELICS, TINY_HOUSE)


def test_ectoplasm_adds_one_energy_at_each_turn_start():
    state = new_game(deck=(), relics=(ECTOPLASM,), enemy_attack=0)
    assert (state.energy, state.extra_energy_per_turn) == (4, 1)
    second_turn = step(state, EndTurn())
    assert (second_turn.turn, second_turn.energy) == (2, 4)


def test_ectoplasm_blocks_golden_idol_gold_in_either_relic_order():
    for relics in ((ECTOPLASM, GOLDEN_IDOL), (GOLDEN_IDOL, ECTOPLASM)):
        state = new_game(deck=(STRIKE_RED.key,), cards=CARDS,
                         relics=relics, enemy_hp=1, player_gold=3,
                         hand_size=1)
        won = step(state, PlayCard(0))
        assert (won.winner, won.player_gold, won.energy) == ("player", 3, 3)


def test_ectoplasm_blocks_claimable_gold_reward():
    run = new_run((), {}, player_hp=10, gold=2, relics=(ECTOPLASM,))
    offered = equip_relic(run, TINY_HOUSE)
    assert offered.pending_gold_rewards == (3,)
    claimed = claim_gold_reward(offered)
    assert claimed.gold == 2
    assert claimed.pending_gold_rewards == ()


def test_ectoplasm_is_registered_and_encodes_both_effects():
    assert RELICS[ECTOPLASM.key] is ECTOPLASM
    tokens = mechanic_tokens(ECTOPLASM)
    assert any(token.trigger == Trigger.EQUIP for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_ENERGY_PER_TURN
               and token.resource == Resource.ENERGY for token in tokens)
    assert any(token.effect_type == EffectType.PREVENT_GOLD_GAIN
               and token.resource == Resource.PLAYER_GOLD for token in tokens)
