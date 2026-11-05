from math import log1p

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (DiscardCard, EffectType, EndTurn, EnemyDefinition,
                           PlayCard, Resource, Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, PREPARED, SNEAKY_STRIKE


@pytest.mark.parametrize("key,damage", (("BGSneakyStrike", 3), ("BGSneakyStrike+", 4)))
def test_sneaky_strike_refunds_energy_only_after_discard(key, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [key]
    without_discard = step(state, PlayCard(0))
    assert (without_discard.enemy_hp, without_discard.energy) == (10 - damage, 1)

    ready = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    ready.hand = [PREPARED.key, key, "BGDefend_G"]
    pending = step(ready, PlayCard(0))
    discarded = step(pending, DiscardCard(1))
    assert discarded.hand == [key]
    after = step(discarded, PlayCard(0))
    assert (after.enemy_hp, after.energy) == (10 - damage, 3)


def test_sneaky_strike_is_registered_and_encodes_condition():
    assert CARDS[SNEAKY_STRIKE.key] is SNEAKY_STRIKE
    assert CARDS[SNEAKY_STRIKE.upgrade.key] is SNEAKY_STRIKE.upgrade
    for card in (SNEAKY_STRIKE, SNEAKY_STRIKE.upgrade):
        assert card.strike
        tokens = mechanic_tokens(card)
        assert [token.effect_type for token in tokens if token.effect_type] == [
            EffectType.DEAL_DAMAGE, EffectType.GAIN_ENERGY_IF_DISCARDED_THIS_TURN]
        assert any(token.effect_type == EffectType.GAIN_ENERGY_IF_DISCARDED_THIS_TURN and
                   token.resource == Resource.CARDS_DISCARDED_THIS_TURN for token in tokens)


def test_sneaky_strike_refund_is_per_turn_and_targeted_damage_remains_separate():
    for card, damage in ((SNEAKY_STRIKE, 3), (SNEAKY_STRIKE.upgrade, 4)):
        state = new_game(deck=(), cards=CARDS, enemies=(
            EnemyDefinition("first", 10, 0), EnemyDefinition("second", 10, 0)))
        state.hand = [PREPARED.key, card.key, "BGDefend_G"]
        pending = step(state, PlayCard(0))
        discarded = step(pending, DiscardCard(1))
        next_turn = step(discarded, EndTurn())
        next_turn.hand = [card.key]
        assert next_turn.cards_discarded_this_turn == 0
        played = step(next_turn, PlayCard(0, enemy_index=1))
        assert [enemy.hp for enemy in played.enemy_members] == [10, 10 - damage]
        assert played.energy == next_turn.energy - 2

        effects = [token for token in mechanic_tokens(card) if token.kind == 5]
        assert [token.effect_type for token in effects] == [
            EffectType.DEAL_DAMAGE, EffectType.GAIN_ENERGY_IF_DISCARDED_THIS_TURN]
        assert [token.target for token in effects] == [Target.ENEMY, Target.SELF]
        assert [token.amount for token in effects] == [log1p(damage), log1p(2)]
