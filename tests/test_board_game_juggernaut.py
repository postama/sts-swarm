import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseEnemyTarget, Effect, EffectType,
                           PlayCard, Resource, Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, JUGGERNAUT
from spire_rl.game.content.board_game.powers import JUGGERNAUT as POWER
from spire_rl.game.content.board_game.relics import BIRD_FACED_URN
from spire_rl.game.definitions import DamageKind


BLOCK = CardDefinition("block-after-juggernaut", 0, (
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
))


def test_juggernaut_card_and_upgrade_apply_source_stack_values():
    assert CARDS[JUGGERNAUT.key] is JUGGERNAUT
    assert JUGGERNAUT.cost == JUGGERNAUT.upgrade.cost == 2
    for card, stacks in ((JUGGERNAUT, 1), (JUGGERNAUT.upgrade, 2)):
        state = new_game(deck=(), cards={card.key: card, BLOCK.key: BLOCK},
                         enemy_hp=20, enemy_attack=0)
        state.hand = [card.key, BLOCK.key]
        state = step(state, PlayCard(0))
        assert state.power_stacks[POWER.key] == stacks
        state = step(state, PlayCard(0))
        state = step(state, ChooseEnemyTarget(0))
        assert state.enemy_hp == 20 - stacks


def test_juggernaut_card_encodes_power_and_block_trigger():
    for card, stacks in ((JUGGERNAUT, 1), (JUGGERNAUT.upgrade, 2)):
        tokens = mechanic_tokens(card)
        assert any(t.effect_type == EffectType.APPLY_POWER
                   and t.amount == math.log1p(stacks) for t in tokens)
        assert any(t.trigger == Trigger.PLAYER_BLOCK_GAINED for t in tokens)


def test_juggernaut_reacts_to_bird_faced_urn_on_its_own_play():
    state = new_game(deck=(), cards=CARDS, relics=(BIRD_FACED_URN,),
                     enemy_hp=10, enemy_attack=0)
    state.hand = [JUGGERNAUT.key]
    pending = step(state, PlayCard(0))
    assert pending.block == 1
    assert pending.power_stacks[POWER.key] == 1
    assert pending.pending_enemy_target_effects
    resolved = step(pending, ChooseEnemyTarget(0))
    assert resolved.enemy_hp == 9


def test_juggernaut_power_stops_triggering_at_twenty_block():
    for starting_block, triggers in ((18, True), (19, False)):
        state = new_game(deck=(), cards={JUGGERNAUT.key: JUGGERNAUT,
                                         BLOCK.key: BLOCK}, enemy_hp=20)
        state.hand = [JUGGERNAUT.key, BLOCK.key]
        powered = step(state, PlayCard(0))
        powered.block = starting_block
        gained = step(powered, PlayCard(0))
        assert gained.block == starting_block + 1
        assert bool(gained.pending_enemy_target_effects) == triggers


def test_juggernaut_power_encodes_block_cap_and_chosen_damage_target():
    triggered = POWER.triggered_effects[0]
    assert triggered.trigger == Trigger.PLAYER_BLOCK_GAINED
    assert triggered.max_player_block_exclusive == 20
    assert triggered.scale_with_power_stacks
    damage = triggered.effects[0]
    assert (damage.type, damage.target, damage.damage_kind) == (
        EffectType.DEAL_DAMAGE, Target.CHOSEN_ENEMY, DamageKind.THORNS)
    tokens = mechanic_tokens(POWER)
    assert any(token.kind == 61
               and token.resource == Resource.PLAYER_BLOCK
               and token.amount == math.log1p(20) for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.CHOSEN_ENEMY for token in tokens)
