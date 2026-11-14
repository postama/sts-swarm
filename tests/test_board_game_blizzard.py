from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, Effect, EffectType,
                           EnemyDefinition, PlayCard, Resource, Target,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import BLIZZARD, CARDS
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING
from spire_rl.game.content.board_game.powers import CURL_UP, SPIKER


def test_blizzard_hits_for_each_frost_not_other_orbs():
    for card, expected_damage in ((BLIZZARD, 4), (BLIZZARD.upgraded(), 6)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1, orb_slots=3)
        state.hand = [card.key]
        state.orbs = [FROST, LIGHTNING, FROST]
        pending = step(state, PlayCard(0))
        assert legal_actions(pending) == (ChooseEnemyTarget(0),)
        result = step(pending, ChooseEnemyTarget(0))
        assert result.enemy_hp == state.enemy_hp - expected_damage
        assert result.energy == state.energy - 1


def test_blizzard_without_frost_deals_no_damage():
    state = new_game(deck=(BLIZZARD.key,), cards=CARDS, hand_size=1,
                     orb_slots=2)
    state.hand = [BLIZZARD.key]
    state.orbs = [LIGHTNING]
    result = step(step(state, PlayCard(0)), ChooseEnemyTarget(0))
    assert result.enemy_hp == state.enemy_hp


def test_blizzard_zero_frost_reaches_spiker_without_dealing_damage():
    enemy = EnemyDefinition("blizzard_zero_frost_spiker", 10, 0,
                            prebattle_effects=(Effect(EffectType.APPLY_POWER, 1,
                                                      Target.ENEMY, power=SPIKER),))
    state = new_game(deck=(), cards={BLIZZARD.key: BLIZZARD}, enemy=enemy,
                     player_hp=20)
    state.hand = [BLIZZARD.key]
    result = step(step(state, PlayCard(0)), ChooseEnemyTarget(0))
    assert (result.enemy_hp, result.player_hp) == (10, 19)
    assert any(token.kind == 184 for token in mechanic_tokens(BLIZZARD))


def test_blizzard_separate_frost_hits_let_curl_up_block_second_hit():
    enemy = EnemyDefinition("blizzard_curl_up_enemy", 3, 0,
                            prebattle_effects=(Effect(EffectType.APPLY_POWER, 1,
                                                      Target.ENEMY, power=CURL_UP),))
    state = new_game(deck=(), cards={BLIZZARD.key: BLIZZARD}, enemy=enemy,
                     orb_slots=2)
    state.hand = [BLIZZARD.key]
    state.orbs = [FROST, FROST]
    result = step(step(state, PlayCard(0)), ChooseEnemyTarget(0))
    assert (result.enemy_hp, result.enemy_block, result.enemy_curl_up) == (1, 0, 0)


def test_blizzard_encoder_preserves_area_target_and_frost_filter():
    for card in (BLIZZARD, BLIZZARD.upgraded()):
        effects = [t for t in mechanic_tokens(card) if t.effect_type]
        assert effects[0].effect_type == EffectType.DEAL_DAMAGE_PER_ORB
        assert effects[0].target == Target.CHOSEN_ENEMY_ROW
        assert effects[0].resource == Resource.ORBS_IN_PLAY
        assert effects[0].snapshot_before_effects == 1
        assert any(t.entity_type == 5 for t in mechanic_tokens(card))
        assert card.effects[0].orb is FROST


def test_blizzard_hits_chosen_row_and_boss_once_per_frost():
    enemies = tuple(EnemyDefinition(f"blizzard-{index}", 10, 0)
                    for index in range(4))
    for card, damage in ((BLIZZARD, 2), (BLIZZARD.upgrade, 3)):
        state = new_game(deck=(), cards=CARDS, enemies=enemies,
                         enemy_rows=(0, 1, 1, 2), boss_enemy_index=3,
                         orb_slots=2)
        state.hand = [card.key]
        state.orbs = [FROST, FROST]
        state.enemy_members[1].block = 1
        pending = step(state, PlayCard(0))
        assert [enemy.hp for enemy in pending.enemy_members] == [10] * 4
        assert legal_actions(pending) == (
            ChooseEnemyTarget(0), ChooseEnemyTarget(1), ChooseEnemyTarget(3))
        chosen = step(pending, ChooseEnemyTarget(1))
        assert [enemy.hp for enemy in chosen.enemy_members] == [
            10, 10 - 2 * damage + 1, 10 - 2 * damage, 10 - 2 * damage]
        assert chosen.enemy_members[1].block == 0
