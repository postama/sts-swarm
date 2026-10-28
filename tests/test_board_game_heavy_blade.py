import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import HEAVY_BLADE
from spire_rl.game.content.board_game.cards.heavy_blade import UPGRADED


def test_heavy_blade_triples_strength_bonus():
    state = new_game(deck=(HEAVY_BLADE.key,), cards={HEAVY_BLADE.key: HEAVY_BLADE}, hand_size=1)
    state.player_strength = 2
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (21, 1)


def test_upgraded_heavy_blade_quintuples_strength_bonus():
    assert HEAVY_BLADE.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    state.player_strength = 2
    assert step(state, PlayCard(0)).enemy_hp == 17


def test_source_heavy_blade_multiplies_strength_for_damage_without_changing_stacks():
    state = new_game(deck=(HEAVY_BLADE.key,),
                     cards={HEAVY_BLADE.key: HEAVY_BLADE}, hand_size=1,
                     enemy_hp=30)
    state.player_strength = 3
    state.enemy_block = 4
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_block, result.player_strength) == (22, 0, 3)

    for card, multiplier in ((HEAVY_BLADE, 3), (UPGRADED, 5)):
        assert any(token.kind == 5
                   and token.effect_type == EffectType.DEAL_DAMAGE
                   and token.target == Target.ENEMY
                   and token.resource == Resource.ENEMY_HP
                   and token.strength_multiplier == math.log1p(multiplier)
                   for token in mechanic_tokens(card))
