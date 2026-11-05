from math import log1p

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (DiscardCard, EffectType, EnemyDefinition, PlayCard,
                           Resource, Target, legal_actions, new_game, step)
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


def test_all_out_attack_damages_each_enemy_before_chosen_discard():
    for card, damage in ((ALL_OUT_ATTACK, 2),
                         (ALL_OUT_ATTACK.upgrade, 3)):
        state = new_game(deck=(), cards=CARDS,
                         enemies=(EnemyDefinition("first", 8, 0),
                                  EnemyDefinition("second", 8, 0)))
        state.hand = [card.key, "BGDefend_G"]
        pending = step(state, PlayCard(0))
        assert [enemy.hp for enemy in pending.enemy_members] == [8 - damage] * 2
        assert legal_actions(pending) == (DiscardCard(0),)
        effects = [t for t in mechanic_tokens(card) if t.kind == 5]
        assert [t.effect_type for t in effects] == [
            EffectType.DEAL_DAMAGE, EffectType.DISCARD_CHOSEN_HAND]
        assert effects[0].target == Target.ALL_ENEMIES
        assert effects[0].amount == log1p(damage)
        assert effects[1].resource == Resource.HAND_CARDS
