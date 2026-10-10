from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard, Resource,
                           Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.powers import JUGGERNAUT, POWERS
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
    assert (state.block, state.enemy_hp) == (1, 18)
    state = step(state, PlayCard(0))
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
               t.damage_kind == DamageKind.THORNS for t in tokens)
