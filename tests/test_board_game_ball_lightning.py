from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EnemyDefinition,
                           PlayCard, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import BALL_LIGHTNING, CARDS
from spire_rl.game.content.board_game.orbs import LIGHTNING


def test_ball_lightning_deals_attack_damage_then_channels_lightning():
    assert CARDS["BGBallLightning"] is BALL_LIGHTNING
    assert CARDS["BGBallLightning+"] is BALL_LIGHTNING.upgrade
    for card, damage in ((BALL_LIGHTNING, 1), (BALL_LIGHTNING.upgrade, 2)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1, enemy_attack=0)
        state.player_strength = 1
        result = step(state, PlayCard(0))
        assert result.enemy_hp == state.enemy_hp - damage - 1
        assert result.orbs == [LIGHTNING]
        assert result.energy == 2


def test_ball_lightning_encodes_ordered_damage_and_channel():
    effects = [token.effect_type for token in mechanic_tokens(BALL_LIGHTNING)
               if token.effect_type]
    assert effects.index(EffectType.DEAL_DAMAGE) < effects.index(EffectType.CHANNEL_ORB)


def test_ball_lightning_attack_precedes_independently_targeted_lightning_evoke():
    enemies = (EnemyDefinition("ball-lightning-first", 5, 0),
               EnemyDefinition("ball-lightning-second", 5, 0))
    state = new_game(deck=(), cards=CARDS, enemies=enemies, orb_slots=1)
    state.hand = [BALL_LIGHTNING.key]
    state.orbs = [LIGHTNING]
    pending = step(state, PlayCard(0, enemy_index=0))
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    resolved = step(pending, ChooseEnemyTarget(1))
    assert [enemy.hp for enemy in resolved.enemy_members] == [4, 3]
    assert resolved.orbs == [LIGHTNING]


def test_ball_lightning_strength_scales_attack_but_not_full_slot_evoke():
    state = new_game(deck=(BALL_LIGHTNING.key,), cards=CARDS, hand_size=1,
                     orb_slots=1, enemy_attack=0)
    state.orbs = [LIGHTNING]
    state.player_strength = 2
    state.enemy_block = 2

    result = step(state, PlayCard(0))

    # The 3-damage Attack consumes 2 Block; the Orb then deals 2 Thorns damage.
    assert result.enemy_block == 0
    assert result.enemy_hp == state.enemy_hp - 3
    assert result.orbs == [LIGHTNING]
