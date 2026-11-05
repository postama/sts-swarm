from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EnemyDefinition, PlayCard, Resource,
                           Target, new_game, step)
from spire_rl.game.content.board_game.cards import BANE, CARDS


def test_bane_bonus_depends_on_poison_presence():
    for card, base in ((BANE, 2), (BANE.upgraded(), 3)):
        for poison, expected in ((0, base), (1, base + 2), (4, base + 2)):
            state = new_game(deck=(card.key,), cards=CARDS, hand_size=1)
            state.hand = [card.key]
            state.enemy_poison = poison
            result = step(state, PlayCard(0))
            assert result.enemy_hp == state.enemy_hp - expected
            assert result.energy == state.energy - 1


def test_bane_encoder_preserves_poison_relation_and_upgrade_damage():
    base = next(t for t in mechanic_tokens(BANE) if t.effect_type)
    upgraded = next(t for t in mechanic_tokens(BANE.upgraded()) if t.effect_type)
    assert base.effect_type == upgraded.effect_type == EffectType.DEAL_DAMAGE
    assert base.resource == upgraded.resource == Resource.ENEMY_POISON
    assert base.bonus_if_enemy_poisoned == upgraded.bonus_if_enemy_poisoned
    assert upgraded.amount > base.amount


def test_bane_checks_poison_on_the_chosen_enemy():
    for card, base in ((BANE, 2), (BANE.upgraded(), 3)):
        state = new_game(deck=(), cards=CARDS, enemies=(
            EnemyDefinition("first", 10, 0), EnemyDefinition("second", 10, 0)))
        state.hand = [card.key]
        state.enemy_members[1].poison = 1
        result = step(state, PlayCard(0, enemy_index=1))
        assert [enemy.hp for enemy in result.enemy_members] == [10, 10 - base - 2]

        token = next(t for t in mechanic_tokens(card) if t.effect_type)
        assert token.target == Target.ENEMY
