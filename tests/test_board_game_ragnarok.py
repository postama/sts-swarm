from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EnemyDefinition,
                           PlayCard, Target, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, RAGNAROK


def test_ragnarok_keeps_strength_for_each_chosen_hit():
    assert CARDS[RAGNAROK.key] is RAGNAROK
    state = new_game(deck=(RAGNAROK.key,), cards=CARDS, hand_size=1,
                     enemy_hp=10)
    state.player_strength = 1
    state.enemy_block = 3
    result = step(state, PlayCard(0))
    assert (result.enemy_block, result.enemy_hp, result.energy) == (1, 10, 0)
    for _ in range(4):
        assert legal_actions(result) == (ChooseEnemyTarget(0),)
        result = step(result, ChooseEnemyTarget(0))
    assert (result.enemy_block, result.enemy_hp) == (0, 3)


def test_upgraded_ragnarok_adds_one_chosen_hit_and_encodes_targets():
    upgraded = RAGNAROK.upgraded()
    assert CARDS[upgraded.key] is upgraded
    for card, count in ((RAGNAROK, 5), (upgraded, 6)):
        hits = [token for token in mechanic_tokens(card)
                if token.effect_type == EffectType.DEAL_DAMAGE]
        assert len(hits) == count
        assert hits[0].target == Target.ENEMY
        assert all(hit.target == Target.CHOSEN_ENEMY for hit in hits[1:])
        assert SemanticEntityEncoder()(card).shape == (64,)
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1,
                     enemy_hp=10)
    state.enemy_block = 3
    result = step(state, PlayCard(0))
    for _ in range(5):
        result = step(result, ChooseEnemyTarget(0))
    assert (result.enemy_block, result.enemy_hp) == (0, 7)


def test_ragnarok_chooses_each_followup_target_independently():
    state = new_game(deck=(RAGNAROK.key,), cards=CARDS, hand_size=1,
                     enemies=(EnemyDefinition("first", 10, 0),
                              EnemyDefinition("second", 10, 0)))
    result = step(state, PlayCard(0, enemy_index=1))
    assert (result.enemy_hp, result.enemy_members[1].hp) == (10, 9)
    for index in (0, 1, 0, 0):
        assert set(legal_actions(result)) == {
            ChooseEnemyTarget(0), ChooseEnemyTarget(1)}
        result = step(result, ChooseEnemyTarget(index))
    assert (result.enemy_hp, result.enemy_members[1].hp) == (7, 8)


def test_ragnarok_consumes_weak_and_next_attack_strength_after_last_hit():
    state = new_game(deck=(RAGNAROK.key,), cards=CARDS, hand_size=1,
                     enemy_hp=20)
    state.player_weak = 2
    state.player_strength = 2
    state.next_attack_strength = 2
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.player_weak, result.player_strength) == (18, 2, 2)
    for _ in range(3):
        result = step(result, ChooseEnemyTarget(0))
        assert (result.player_weak, result.player_strength) == (2, 2)
    result = step(result, ChooseEnemyTarget(0))
    assert (result.enemy_hp, result.player_weak, result.player_strength,
            result.next_attack_strength) == (10, 1, 0, 0)


def test_ragnarok_uses_and_consumes_vulnerable_once_per_target():
    state = new_game(deck=(RAGNAROK.key,), cards=CARDS, hand_size=1,
                     enemies=(EnemyDefinition("first", 20, 0),
                              EnemyDefinition("second", 20, 0)))
    state.enemy_vulnerable = 2
    state.enemy_members[1].vulnerable = 2
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_vulnerable) == (18, 2)
    for index in (1, 0, 1, 1):
        result = step(result, ChooseEnemyTarget(index))
    assert (result.enemy_hp, result.enemy_vulnerable) == (16, 1)
    assert (result.enemy_members[1].hp, result.enemy_members[1].vulnerable) == (14, 1)


def test_ragnarok_recalculates_vulnerable_when_switching_away_and_back():
    state = new_game(deck=(RAGNAROK.key,), cards=CARDS, hand_size=1,
                     enemies=(EnemyDefinition("vulnerable", 20, 0),
                              EnemyDefinition("normal", 20, 0)))
    state.enemy_vulnerable = 1
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_vulnerable) == (18, 1)
    for index in (1, 0, 1, 0):
        result = step(result, ChooseEnemyTarget(index))
    assert (result.enemy_hp, result.enemy_vulnerable) == (14, 0)
    assert (result.enemy_members[1].hp, result.enemy_members[1].vulnerable) == (18, 0)
