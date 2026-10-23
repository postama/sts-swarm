from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseEnemyTarget, Effect, EffectType,
                           EnemyDefinition, PlayCard, Resource, Target, Trigger,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.powers import JUGGERNAUT, POWERS
from spire_rl.game.content.board_game.relics import BIRD_FACED_URN
from spire_rl.game.definitions import DamageKind


GRANT = CardDefinition("grant-juggernaut", 0, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=JUGGERNAUT),
), power=True)
BLOCK = CardDefinition("block-juggernaut", 0, (
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
))
CARDS = {card.key: card for card in (GRANT, BLOCK)}


def test_juggernaut_deals_stacked_thorns_damage_for_each_block_gain():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [GRANT.key, BLOCK.key, BLOCK.key]
    state = step(state, PlayCard(0))
    state = step(state, PlayCard(0))
    assert legal_actions(state) == (ChooseEnemyTarget(0),)
    state = step(state, ChooseEnemyTarget(0))
    assert (state.block, state.enemy_hp) == (1, 18)
    state = step(state, PlayCard(0))
    state = step(state, ChooseEnemyTarget(0))
    assert (state.block, state.enemy_hp) == (2, 16)


def test_juggernaut_does_not_fire_when_resulting_block_is_twenty():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [GRANT.key, BLOCK.key]
    state.block = 19
    state = step(step(state, PlayCard(0)), PlayCard(0))
    assert (state.block, state.enemy_hp) == (20, 20)


def test_juggernaut_power_is_registered_and_encodes_block_limit():
    assert POWERS[JUGGERNAUT.key] is JUGGERNAUT
    tokens = mechanic_tokens(JUGGERNAUT)
    assert any(t.trigger == Trigger.PLAYER_BLOCK_GAINED for t in tokens)
    assert any(t.resource == Resource.PLAYER_BLOCK and t.amount > 0 for t in tokens)
    assert any(t.effect_type == EffectType.DEAL_DAMAGE and
               t.target == Target.CHOSEN_ENEMY and
               t.damage_kind == DamageKind.THORNS for t in tokens)


def test_juggernaut_chooses_a_living_enemy_after_block_from_a_relic():
    power_card = CardDefinition("second-power", 0, (), power=True)
    cards = {card.key: card for card in (GRANT, power_card)}
    state = new_game(deck=(), cards=cards, relics=(BIRD_FACED_URN,),
                     enemies=(EnemyDefinition("first", 8, 0),
                              EnemyDefinition("second", 8, 0)))
    state.hand = [GRANT.key, power_card.key]
    state = step(state, PlayCard(0))
    assert state.block == 1
    assert set(legal_actions(state)) == {ChooseEnemyTarget(0), ChooseEnemyTarget(1)}
    state = step(state, ChooseEnemyTarget(0))
    assert state.enemy_hp == 6
    state = step(state, PlayCard(0))
    assert state.block == 2
    assert set(legal_actions(state)) == {ChooseEnemyTarget(0), ChooseEnemyTarget(1)}
    chosen = step(state, ChooseEnemyTarget(1))
    assert (chosen.enemy_hp, chosen.enemy_members[1].hp) == (6, 6)
