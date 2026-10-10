import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseRetainCards, EffectType, EndTurn,
                           IllegalAction, Trigger, UseRelic, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.powers import ONE_TURN_RETAIN_CARDS
from spire_rl.game.content.board_game.relics import RELICS, RUNIC_PYRAMID


def test_runic_pyramid_retains_any_subset_once_per_combat():
    assert RELICS[RUNIC_PYRAMID.key] is RUNIC_PYRAMID
    state = new_game(deck=(), cards=CARDS, relics=(RUNIC_PYRAMID,),
                     enemy_attack=0, hand_size=1)
    state.hand = ["BGStrike_R", "BGDefend_R", "BGStrike_B"]
    assert UseRelic(0) in legal_actions(state)
    activated = step(state, UseRelic(0))
    assert activated.relic_uses == [1]
    assert activated.power_stacks[ONE_TURN_RETAIN_CARDS.key] == 1
    assert UseRelic(0) not in legal_actions(activated)
    pending = step(activated, EndTurn())
    assert ChooseRetainCards() in legal_actions(pending)
    assert ChooseRetainCards((0, 1, 2)) in legal_actions(pending)
    retained = step(pending, ChooseRetainCards((0, 2)))
    assert retained.hand[:2] == ["BGStrike_R", "BGStrike_B"]
    assert retained.retained_hand_indices == {0, 1}
    assert not retained.temporary_retain_all
    assert ONE_TURN_RETAIN_CARDS.key not in retained.power_stacks
    with pytest.raises(IllegalAction):
        step(retained, UseRelic(0))
    assert state.relic_uses == [0]


def test_runic_pyramid_activation_and_temporary_power_are_encoded():
    tokens = mechanic_tokens(RUNIC_PYRAMID)
    assert any(token.trigger == Trigger.RELIC_ACTIVATE for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_POWER for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_TEMP_RETAIN_ALL
               for token in tokens)
    assert any(token.kind == 54 and token.trigger == Trigger.END_TURN
               for token in tokens)
