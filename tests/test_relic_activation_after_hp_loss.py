import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (Effect, EffectType, IllegalAction, RelicDefinition,
                           Resource, Target, UseRelic, legal_actions,
                           new_game, step)
from spire_rl.game.engine import _resolve
from spire_rl.game.content.board_game.cards import CARDS


RELIC = RelicDefinition(
    "hp-loss-active-test", (),
    active_effects=(Effect(EffectType.DRAW_CARDS, 1, Target.SELF),),
    active_uses_per_combat=1, active_requires_player_hp_loss=True,
)


def test_relic_unlocks_only_after_actual_hp_loss_and_uses_once():
    state = new_game(deck=(), cards=CARDS, relics=(RELIC,), enemy_attack=0)
    state.draw_pile = ["BGStrike_R"]
    assert UseRelic(0) not in legal_actions(state)
    with pytest.raises(IllegalAction):
        step(state, UseRelic(0))
    state.block = 1
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER))
    assert UseRelic(0) not in legal_actions(state)
    _resolve(state, Effect(EffectType.LOSE_HP, 1, Target.SELF))
    assert UseRelic(0) in legal_actions(state)
    used = step(state, UseRelic(0))
    assert used.hand == ["BGStrike_R"]
    assert UseRelic(0) not in legal_actions(used)


def test_hp_loss_relic_activation_is_typed_model_input():
    tokens = mechanic_tokens(RELIC)
    assert any(token.kind == 58 and token.resource == Resource.PLAYER_HP
               for token in tokens)
    assert SemanticEntityEncoder()(RELIC).shape == (64,)


def test_hp_loss_condition_requires_active_effect():
    with pytest.raises(ValueError, match="HP-loss activation"):
        RelicDefinition("invalid", (), active_requires_player_hp_loss=True)
