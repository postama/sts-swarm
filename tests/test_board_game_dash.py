from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EnemyDefinition, PlayCard,
                           Resource, Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, DASH
from spire_rl.game.content.board_game.powers import SPIKER


def test_dash_deals_two_damage_then_grants_two_block():
    state = new_game(deck=(DASH.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.block, result.energy) == (28, 2, 1)


def test_dash_block_absorbs_delayed_spiker_thorns():
    for card, amount in ((DASH, 2), (DASH.upgrade, 3)):
        spiker = EnemyDefinition("spiker", 10, 0, prebattle_effects=(
            Effect(EffectType.APPLY_POWER, 2, Target.ENEMY, power=SPIKER),))
        state = new_game(deck=(), cards=CARDS, enemy=spiker, player_hp=10)
        state.hand = [card.key]
        result = step(state, PlayCard(0))
        assert (result.enemy_hp, result.player_hp, result.block) == (
            10 - amount, 10, amount - 2)

        effects = [token for token in mechanic_tokens(card) if token.kind == 5]
        assert [token.effect_type for token in effects] == [
            EffectType.DEAL_DAMAGE, EffectType.GAIN_BLOCK]
        assert [token.resource for token in effects] == [
            Resource.ENEMY_HP, Resource.PLAYER_BLOCK]
        assert [token.amount for token in effects] == [log1p(amount)] * 2
