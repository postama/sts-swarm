import pytest
from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (DiscardCard, EffectType, EnemyDefinition, PlayCard,
                           Resource, Target, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, DAGGER_THROW


@pytest.mark.parametrize("key,damage", (("BGDaggerThrow", 2), ("BGDaggerThrow+", 3)))
def test_dagger_throw_damages_draws_then_chooses_discard(key, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [key, "BGDefend_G"]
    state.draw_pile = ["BGStrike_G"]
    pending = step(state, PlayCard(0))
    assert (pending.enemy_hp, pending.hand, pending.pending_discard_count) == (
        10 - damage, ["BGDefend_G", "BGStrike_G"], 1)
    assert legal_actions(pending) == (DiscardCard(0), DiscardCard(1))
    after = step(pending, DiscardCard(1))
    assert (after.hand, after.discard_pile) == (
        ["BGDefend_G"], [key, "BGStrike_G"])


def test_dagger_throw_is_registered_and_encodes_order():
    assert CARDS[DAGGER_THROW.key] is DAGGER_THROW
    assert CARDS[DAGGER_THROW.upgrade.key] is DAGGER_THROW.upgrade
    for card in (DAGGER_THROW, DAGGER_THROW.upgrade):
        assert [token.effect_type for token in mechanic_tokens(card) if token.effect_type] == [
            EffectType.DEAL_DAMAGE, EffectType.DRAW_CARDS,
            EffectType.DISCARD_CHOSEN_HAND]


def test_dagger_throw_targets_one_enemy_then_can_discard_drawn_card():
    for card, damage in ((DAGGER_THROW, 2), (DAGGER_THROW.upgrade, 3)):
        state = new_game(deck=(), cards=CARDS, enemies=(
            EnemyDefinition("first", 10, 0), EnemyDefinition("second", 10, 0)))
        state.hand = [card.key, "BGDefend_G"]
        state.draw_pile = ["BGTactician"]
        pending = step(state, PlayCard(0, enemy_index=1))
        assert [enemy.hp for enemy in pending.enemy_members] == [10, 10 - damage]
        assert pending.hand == ["BGDefend_G", "BGTactician"]
        after = step(pending, DiscardCard(1))
        assert after.energy == state.energy - 1 + 2
        assert after.exhaust_pile == ["BGTactician"]

        effects = [token for token in mechanic_tokens(card) if token.kind == 5]
        assert [token.target for token in effects] == [
            Target.ENEMY, Target.SELF, Target.SELF]
        assert [token.resource for token in effects] == [
            Resource.ENEMY_HP, Resource.DRAW_PILE_CARDS, Resource.HAND_CARDS]
        assert [token.amount for token in effects] == [
            log1p(damage), log1p(1), log1p(1)]
