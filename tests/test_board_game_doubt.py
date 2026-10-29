from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EndTurn, PlayCard,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, DOUBT
from spire_rl.game.definitions import EffectType, Target, Trigger


def test_doubt_applies_weak_at_end_of_turn_without_being_playable():
    assert CARDS[DOUBT.key] is DOUBT
    state = new_game(deck=(DOUBT.key,), cards={DOUBT.key: DOUBT}, hand_size=1,
                     enemy_attack=0)
    assert PlayCard(0) not in legal_actions(state)
    after = step(state, EndTurn())
    assert (after.player_weak, after.player_hp) == (1, 30)
    assert state.player_weak == 0


def test_doubt_weak_reduces_and_is_consumed_by_next_attack():
    strike = CardDefinition("test-doubt-strike", 0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),),
        card_kind=CardKind.ATTACK)
    state = new_game(deck=(DOUBT.key,), cards={DOUBT.key: DOUBT,
                                             strike.key: strike},
                     hand_size=1, enemy_attack=0)
    weakened = step(state, EndTurn())
    weakened.hand = [strike.key]
    attacked = step(weakened, PlayCard(0))
    assert (attacked.enemy_hp, attacked.player_weak) == (29, 0)


def test_doubt_encoder_exposes_timed_player_weak():
    tokens = mechanic_tokens(DOUBT)
    assert any(token.trigger == Trigger.END_TURN for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_WEAK
               and token.target == Target.PLAYER for token in tokens)
