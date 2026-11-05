"""Pinned source: cards/BGGreen/BGCorpseExplosion.java and card text."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, EnemyDefinition,
                           PlayCard, Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, CORPSE_EXPLOSION
from spire_rl.game.content.board_game.powers import CORPSE_EXPLOSION as POWER


STRIKE = CardDefinition("corpse_test_strike", 1, (
    Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),
))


def _state(key="BGCorpseExplosion"):
    state = new_game(deck=(), cards={**CARDS, STRIKE.key: STRIKE},
                     enemies=(EnemyDefinition("marked", 3, 0),
                              EnemyDefinition("row_ally", 10, 0),
                              EnemyDefinition("other_row", 10, 0)),
                     enemy_rows=(0, 0, 1))
    state.hand = [key]
    return state


def test_corpse_explosion_attaches_then_damages_its_row_and_discards():
    attached = step(_state(), PlayCard(0))
    assert (attached.enemy_poison, attached.enemy_power_stacks[POWER.key]) == (2, 6)
    assert attached.enemy_attached_cards == [(POWER.key, CORPSE_EXPLOSION.key)]
    assert CORPSE_EXPLOSION.key not in attached.discard_pile
    attached.switch_enemy(1)
    attached.enemy_block = 1
    attached.switch_enemy(0)
    attached.hand = [STRIKE.key]
    exploded = step(attached, PlayCard(0))
    assert exploded.enemy_hp == 0
    assert exploded.discard_pile.count(CORPSE_EXPLOSION.key) == 1
    exploded.switch_enemy(1)
    assert (exploded.enemy_hp, exploded.enemy_block) == (5, 0)
    exploded.switch_enemy(2)
    assert exploded.enemy_hp == 10


def test_corpse_explosion_upgrade_and_existing_attachment():
    upgraded = CARDS["BGCorpseExplosion+"]
    assert (CORPSE_EXPLOSION.cost, upgraded.cost) == (2, 2)
    assert [effect.amount for effect in upgraded.effects] == [3, 10]
    attached = step(_state(), PlayCard(0))
    attached.hand = [upgraded.key]
    attached.energy = 3
    second = step(attached, PlayCard(0, enemy_index=1))
    assert upgraded.key in second.discard_pile
    second.switch_enemy(1)
    assert second.enemy_poison == 3
    assert second.enemy_attached_cards == []


def test_corpse_explosion_model_inputs_include_poison_and_death_row_damage():
    tokens = mechanic_tokens(CORPSE_EXPLOSION)
    assert any(token.effect_type == EffectType.APPLY_POISON
               and token.target == Target.ENEMY and token.amount == math.log1p(2)
               for token in tokens)
    assert any(token.effect_type == EffectType.ATTACH_CARD_TO_ENEMY
               and token.target == Target.ENEMY and token.amount == math.log1p(6)
               for token in tokens)
    assert any(token.trigger == Trigger.ENEMY_DEFEATED for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ENEMY_ROW for token in tokens)


def test_poison_kill_resolves_attached_explosion():
    state = new_game(deck=(), cards=CARDS, enemies=(
        EnemyDefinition("marked", 2, 0), EnemyDefinition("ally", 10, 0)),
        enemy_rows=(0, 0))
    state.hand = [CORPSE_EXPLOSION.key]
    attached = step(state, PlayCard(0))
    result = step(attached, EndTurn())
    assert result.enemy_hp == 0
    result.switch_enemy(1)
    assert result.enemy_hp == 4
    assert result.enemy_attached_cards == []
    assert (result.hand + result.draw_pile + result.discard_pile).count(
        CORPSE_EXPLOSION.key) == 1


def test_upgraded_explosion_uses_ten_damage_on_marked_row():
    upgraded = CORPSE_EXPLOSION.upgrade
    attached = step(_state(upgraded.key), PlayCard(0))
    assert (attached.enemy_poison, attached.enemy_power_stacks[POWER.key]) == (3, 10)
    attached.hand = [STRIKE.key]
    exploded = step(attached, PlayCard(0))
    assert [enemy.hp for enemy in exploded.enemy_members] == [0, 0, 10]
    assert exploded.discard_pile.count(upgraded.key) == 1


def test_last_enemy_death_discards_attachment_without_extra_damage():
    state = new_game(deck=(), cards=CARDS,
                     enemies=(EnemyDefinition("last", 2, 0),))
    state.hand = [CORPSE_EXPLOSION.key]
    attached = step(state, PlayCard(0))
    won = step(attached, EndTurn())
    assert won.winner == "player"
    assert won.enemy_attached_cards == []
    assert won.discard_pile.count(CORPSE_EXPLOSION.key) == 1
