from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EnemyDefinition, PlayCard, Resource,
                           Target, new_game, step)
from spire_rl.game.content.board_game.cards import BARRAGE, CARDS
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING
from spire_rl.game.content.board_game.powers import CURL_UP


def test_barrage_hits_once_per_orb_and_upgrade_adds_one_hit():
    for card, hit_count in ((BARRAGE, 2), (BARRAGE.upgraded(), 3)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1, orb_slots=3)
        state.hand = [card.key]
        state.orbs = [FROST, LIGHTNING]
        result = step(state, PlayCard(0))
        assert result.enemy_hp == state.enemy_hp - hit_count
        assert result.energy == state.energy - 1


def test_barrage_zero_orbs_has_no_base_hits_but_upgrade_has_one():
    for card, hit_count in ((BARRAGE, 0), (BARRAGE.upgraded(), 1)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1)
        state.hand = [card.key]
        result = step(state, PlayCard(0))
        assert result.enemy_hp == state.enemy_hp - hit_count


def test_barrage_upgrade_extra_hit_consumes_curl_up_block():
    enemy = EnemyDefinition("barrage-curl-up-enemy", 3, 0,
                            prebattle_effects=(Effect(EffectType.APPLY_POWER, 1,
                                                      Target.ENEMY, power=CURL_UP),))
    for card, expected_block in ((BARRAGE, 1), (BARRAGE.upgrade, 0)):
        state = new_game(deck=(), cards={card.key: card}, enemy=enemy,
                         orb_slots=2)
        state.hand = [card.key]
        state.orbs = [FROST, LIGHTNING]
        result = step(state, PlayCard(0))
        assert (result.enemy_hp, result.enemy_block) == (2, expected_block)


def test_barrage_strength_applies_to_each_separate_hit_after_block():
    state = new_game(deck=(BARRAGE.key,), cards=CARDS, hand_size=1,
                     orb_slots=2, enemy_attack=0)
    state.orbs = [FROST, LIGHTNING]
    state.player_strength = 1
    state.enemy_block = 3

    result = step(state, PlayCard(0))

    assert result.enemy_block == 0
    assert result.enemy_hp == state.enemy_hp - 1


def test_barrage_encoder_marks_orb_count_and_extra_hit():
    base = next(t for t in mechanic_tokens(BARRAGE) if t.effect_type)
    upgraded = next(t for t in mechanic_tokens(BARRAGE.upgraded()) if t.effect_type)
    assert base.effect_type == upgraded.effect_type == EffectType.DEAL_DAMAGE_PER_ORB
    assert base.resource == upgraded.resource == Resource.ORBS_IN_PLAY
    assert base.snapshot_before_effects == upgraded.snapshot_before_effects == 1
    assert base.extra_orb_hits == 0 < upgraded.extra_orb_hits
