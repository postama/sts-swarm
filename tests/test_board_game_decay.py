from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, EndTurn, PlayCard, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, DECAY
from spire_rl.game.definitions import DamageKind, EffectType, Target, Trigger


def test_decay_is_unplayable_and_deals_blockable_end_turn_damage():
    assert CARDS[DECAY.key] is DECAY
    state = new_game(deck=(DECAY.key,), cards={DECAY.key: DECAY}, hand_size=1,
                     enemy_attack=0)
    assert PlayCard(0) not in legal_actions(state)
    unblocked = step(state, EndTurn())
    assert (unblocked.player_hp, unblocked.hand) == (29, [DECAY.key])
    state.block = 1
    blocked = step(state, EndTurn())
    assert blocked.player_hp == 30
    assert state.player_hp == 30


def test_two_decay_copies_each_deal_one_damage_before_end_turn_discard():
    filler = CardDefinition("test-decay-filler", 0, ())
    state = new_game(deck=(filler.key,) * 7,
                     cards={DECAY.key: DECAY, filler.key: filler},
                     hand_size=2, enemy_attack=0)
    state.hand = [DECAY.key, DECAY.key]
    state.block = 1
    result = step(state, EndTurn())
    assert (result.player_hp, result.block) == (29, 0)
    assert result.discard_pile.count(DECAY.key) == 2


def test_decay_encoder_exposes_thorn_damage_and_end_turn_timing():
    tokens = mechanic_tokens(DECAY)
    assert any(token.trigger == Trigger.END_TURN for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.PLAYER
               and token.damage_kind == DamageKind.THORNS for token in tokens)
