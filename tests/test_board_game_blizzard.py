from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EnemyDefinition, PlayCard,
                           Resource, Target, new_game, step)
from spire_rl.game.content.board_game.cards import BLIZZARD, CARDS
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING
from spire_rl.game.content.board_game.powers import CURL_UP, SPIKER


def test_blizzard_hits_for_each_frost_not_other_orbs():
    for card, expected_damage in ((BLIZZARD, 4), (BLIZZARD.upgraded(), 6)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1, orb_slots=3)
        state.hand = [card.key]
        state.orbs = [FROST, LIGHTNING, FROST]
        result = step(state, PlayCard(0))
        assert result.enemy_hp == state.enemy_hp - expected_damage
        assert result.energy == state.energy - 1


def test_blizzard_without_frost_deals_no_damage():
    state = new_game(deck=(BLIZZARD.key,), cards=CARDS, hand_size=1,
                     orb_slots=2)
    state.hand = [BLIZZARD.key]
    state.orbs = [LIGHTNING]
    result = step(state, PlayCard(0))
    assert result.enemy_hp == state.enemy_hp


def test_blizzard_zero_frost_reaches_spiker_without_dealing_damage():
    enemy = EnemyDefinition("blizzard_zero_frost_spiker", 10, 0,
                            prebattle_effects=(Effect(EffectType.APPLY_POWER, 1,
                                                      Target.ENEMY, power=SPIKER),))
    state = new_game(deck=(), cards={BLIZZARD.key: BLIZZARD}, enemy=enemy,
                     player_hp=20)
    state.hand = [BLIZZARD.key]
    result = step(state, PlayCard(0))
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
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_block, result.enemy_curl_up) == (1, 0, 0)


def test_blizzard_encoder_preserves_area_target_and_frost_filter():
    for card in (BLIZZARD, BLIZZARD.upgraded()):
        effects = [t for t in mechanic_tokens(card) if t.effect_type]
        assert effects[0].effect_type == EffectType.DEAL_DAMAGE_PER_ORB
        assert effects[0].target == Target.ALL_ENEMIES
        assert effects[0].resource == Resource.ORBS_IN_PLAY
        assert effects[0].snapshot_before_effects == 1
        assert any(t.entity_type == 5 for t in mechanic_tokens(card))
        assert card.effects[0].orb is FROST
