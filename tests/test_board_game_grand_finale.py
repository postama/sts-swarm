import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EnemyDefinition, PlayCard, Resource,
                           Target, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, GRAND_FINALE


@pytest.mark.parametrize("key,damage", (("BGGrandFinale", 10), ("BGGrandFinale+", 12)))
def test_grand_finale_requires_empty_draw_pile_and_deals_damage(key, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [key]
    state.draw_pile = ["BGDefend_G"]
    assert PlayCard(0) not in legal_actions(state)
    state.draw_pile.clear()
    assert PlayCard(0) in legal_actions(state)
    after = step(state, PlayCard(0))
    assert (after.enemy_hp, after.energy) == (20 - damage, state.energy)


def test_grand_finale_is_registered_and_encodes_restriction():
    assert CARDS[GRAND_FINALE.key] is GRAND_FINALE
    assert CARDS[GRAND_FINALE.upgrade.key] is GRAND_FINALE.upgrade
    for card in (GRAND_FINALE, GRAND_FINALE.upgrade):
        tokens = mechanic_tokens(card)
        assert any(token.kind == 36 and token.resource == Resource.DRAW_PILE_CARDS
                   for token in tokens)
        assert any(token.effect_type == EffectType.DEAL_DAMAGE and
                   token.target == Target.ALL_ENEMIES for token in tokens)


@pytest.mark.parametrize("key,damage", (("BGGrandFinale", 10), ("BGGrandFinale+", 12)))
def test_grand_finale_hits_every_enemy_with_strength_and_individual_block(key, damage):
    state = new_game(deck=(), cards=CARDS, enemies=(
        EnemyDefinition("first", 20, 0), EnemyDefinition("second", 20, 0)))
    state.hand = [key]
    state.player_strength = 2
    state.enemy_block = 3
    after = step(state, PlayCard(0))
    assert [enemy.hp for enemy in after.enemy_members] == [
        20 - (damage + 2 - 3), 20 - (damage + 2)]
    assert [enemy.block for enemy in after.enemy_members] == [0, 0]
