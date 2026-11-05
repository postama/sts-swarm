from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, SWIFT_STRIKE


def test_swift_strike_deals_one_damage_at_zero_cost():
    state = new_game(deck=(SWIFT_STRIKE.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (29, 3)


def test_swift_strike_upgrade_scales_normal_damage_and_keeps_strike_tag():
    for card, damage in ((SWIFT_STRIKE, 1),
                         (SWIFT_STRIKE.upgraded(), 2)):
        state = new_game(deck=(), cards=CARDS)
        state.hand = [card.key]
        state.player_strength = 1
        state.enemy_block = 1
        result = step(state, PlayCard(0))
        assert result.enemy_hp == state.enemy_hp - damage
        assert result.enemy_block == 0
        assert result.energy == state.energy
        assert card.strike
        tokens = mechanic_tokens(card)
        assert any(t.kind == 15 for t in tokens)
        attack = next(t for t in tokens if t.effect_type == EffectType.DEAL_DAMAGE)
        assert attack.target == Target.ENEMY
        assert attack.resource == Resource.ENEMY_HP
        assert attack.amount == log1p(damage)
