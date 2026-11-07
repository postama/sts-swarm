import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EnemyDefinition, EffectType,
                           PlayCard, Resource, Target, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, DOOM_AND_GLOOM
from spire_rl.game.content.board_game.orbs import DARK, FROST


def test_doom_and_gloom_deals_area_attack_damage_before_dark_channel():
    assert CARDS["BGDoomAndGloom"] is DOOM_AND_GLOOM
    assert CARDS["BGDoomAndGloom+"] is DOOM_AND_GLOOM.upgrade
    for card, base_damage in ((DOOM_AND_GLOOM, 2), (DOOM_AND_GLOOM.upgrade, 3)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                         enemy_attack=0)
        state.player_strength = 1
        pending = step(state, PlayCard(0))
        assert pending.enemy_hp == state.enemy_hp
        assert pending.orbs == []
        assert legal_actions(pending) == (ChooseEnemyTarget(0),)
        result = step(pending, ChooseEnemyTarget(0))
        assert result.enemy_hp == state.enemy_hp - base_damage - 1
        assert result.orbs == [DARK]
        assert result.energy == state.energy - 2


def test_doom_and_gloom_encodes_area_damage_then_dark_channel():
    for card, damage in ((DOOM_AND_GLOOM, 2), (DOOM_AND_GLOOM.upgrade, 3)):
        tokens = mechanic_tokens(card)
        effects = [token for token in tokens if token.kind == 5]
        assert [token.effect_type for token in effects[:2]] == [
            EffectType.DEAL_DAMAGE, EffectType.CHANNEL_ORB]
        assert effects[0].target == Target.CHOSEN_ENEMY_ROW
        assert effects[0].resource == Resource.ENEMY_HP
        assert effects[0].amount == math.log1p(damage)
        assert any(token.bonus_per_power_played > 0 for token in tokens)


def test_doom_and_gloom_hits_chosen_row_and_boss_then_evokes_full_orb_row():
    enemies = tuple(EnemyDefinition(f"doom-{index}", 5, 0)
                    for index in range(4))
    state = new_game(deck=(), cards=CARDS, enemies=enemies, orb_slots=1,
                     enemy_rows=(0, 1, 1, 2), boss_enemy_index=3)
    state.hand = [DOOM_AND_GLOOM.key]
    state.enemy_members[1].block = 2
    state.orbs = [FROST]

    pending = step(state, PlayCard(0))
    assert pending.orbs == [FROST]
    assert pending.block == state.block
    assert [enemy.hp for enemy in pending.enemy_members] == [5] * 4
    assert legal_actions(pending) == (
        ChooseEnemyTarget(0), ChooseEnemyTarget(1), ChooseEnemyTarget(3))
    result = step(pending, ChooseEnemyTarget(1))

    assert [(enemy.hp, enemy.block) for enemy in result.enemy_members] == [
        (5, 0), (5, 0), (3, 0), (3, 0)]
    assert result.block == state.block + 1
    assert result.orbs == [DARK]
