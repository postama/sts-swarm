import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import DiscardCard, EffectType, PlayCard, Target, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import ALL_OUT_ATTACK, CARDS


@pytest.mark.parametrize("key,damage", (("BGAllOutAttack", 2), ("BGAllOutAttack+", 3)))
def test_all_out_attack_damages_then_discards(key, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [key, "BGStrike_G", "BGDefend_G"]
    pending = step(state, PlayCard(0))
    assert (pending.enemy_hp, pending.pending_discard_count) == (10 - damage, 1)
    assert legal_actions(pending) == (DiscardCard(0), DiscardCard(1))
    after = step(pending, DiscardCard(1))
    assert (after.hand, after.discard_pile) == (["BGStrike_G"], [key, "BGDefend_G"])


def test_all_out_attack_is_registered_and_encodes_area_damage():
    assert CARDS[ALL_OUT_ATTACK.key] is ALL_OUT_ATTACK
    assert CARDS[ALL_OUT_ATTACK.upgrade.key] is ALL_OUT_ATTACK.upgrade
    for card in (ALL_OUT_ATTACK, ALL_OUT_ATTACK.upgrade):
        tokens = mechanic_tokens(card)
        assert [token.effect_type for token in tokens if token.effect_type] == [
            EffectType.DEAL_DAMAGE, EffectType.DISCARD_CHOSEN_HAND]
        assert any(token.effect_type == EffectType.DEAL_DAMAGE and
                   token.target == Target.ALL_ENEMIES for token in tokens)
