from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Effect, EffectType, EndTurn, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.powers import BUFFER
from spire_rl.game.engine import _resolve


def test_pain_loses_hp_only_with_at_most_two_cards_in_hand():
    for hand_size, expected_hp in ((2, 29), (3, 30)):
        deck = ("BGPain",) + ("BGStrike_R",) * (hand_size - 1)
        state = new_game(deck=deck, cards=CARDS, hand_size=hand_size,
                         enemy_attack=0)
        state.block = 5
        result = step(state, EndTurn())
        assert result.player_hp == expected_hp


def test_two_pain_copies_are_separate_hp_losses_for_buffer():
    state = new_game(deck=("BGPain", "BGPain"), cards=CARDS,
                     hand_size=2, enemy_attack=0)
    state.block = 5
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF,
                           power=BUFFER))
    result = step(state, EndTurn())
    assert result.player_hp == 29
    assert BUFFER.key not in result.power_stacks
    assert state.player_hp == 30


def test_pain_is_unplayable_and_encoded_with_hand_condition():
    pain = CARDS["BGPain"]
    assert pain.playable is False
    assert any(token.effect_type == EffectType.LOSE_HP and
               token.hand_size_condition == 1 and token.max_hand_size > 0
               for token in mechanic_tokens(pain))
