import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardKind, EndTurn, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import BURN, CARDS
from spire_rl.game.definitions import CardTag, DamageKind, EffectType


def test_burn_is_unplayable_and_deals_one_turn_end_damage():
    assert BURN.kind == CardKind.STATUS
    assert any(token.card_kind == CardKind.STATUS for token in mechanic_tokens(BURN))
    assert any(token.card_tag == CardTag.BOARD_GAME_STATUS for token in mechanic_tokens(BURN))
    assert BURN.end_turn_effects[0].damage_kind == DamageKind.THORNS
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.damage_kind == DamageKind.THORNS
               for token in mechanic_tokens(BURN))
    state = new_game(deck=(BURN.key,), cards=CARDS, enemy_attack=0, hand_size=1)
    assert legal_actions(state) == (EndTurn(),)
    result = step(state, EndTurn())
    assert result.player_hp == state.player_hp - 1
    assert result.hand == [BURN.key]


def test_burn_localized_upgrade_is_not_playable_in_pinned_source():
    assert "BGBurn+" not in CARDS
    with pytest.raises(ValueError, match="no upgraded definition"):
        BURN.upgraded()
