from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, SHAME
from spire_rl.game.definitions import EffectType, Target, Trigger


def test_shame_removes_one_block_before_enemy_attack():
    assert CARDS[SHAME.key] is SHAME
    state = new_game(deck=(SHAME.key,), cards={SHAME.key: SHAME}, hand_size=1,
                     enemy_attack=2)
    state.block = 2
    assert PlayCard(0) not in legal_actions(state)
    after = step(state, EndTurn())
    assert after.player_hp == 29
    assert state.player_hp == 30


def test_shame_encoder_exposes_timed_block_loss():
    tokens = mechanic_tokens(SHAME)
    assert any(token.trigger == Trigger.END_TURN for token in tokens)
    assert any(token.effect_type == EffectType.LOSE_BLOCK
               and token.target == Target.PLAYER for token in tokens)


def test_shame_can_resolve_before_or_after_metallicize():
    state = new_game(deck=(), cards={SHAME.key: SHAME}, enemy_attack=1)
    state.hand = [SHAME.key]
    state.player_metallicize = 1
    assert EndTurn(cards_before_metallicize=True) in legal_actions(state)
    metallicize_first = step(state, EndTurn())
    shame_first = step(state, EndTurn(cards_before_metallicize=True))
    assert metallicize_first.player_hp == state.player_hp - 1
    assert shame_first.player_hp == state.player_hp


def test_each_shame_copy_removes_one_block_before_enemy_attack():
    state = new_game(deck=(SHAME.key, SHAME.key),
                     cards={SHAME.key: SHAME}, hand_size=2, enemy_attack=2)
    state.block = 2
    after = step(state, EndTurn())
    assert after.player_hp == 28
    assert state.block == 2
