import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, PlayCard, Resource, Target,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CLOTHESLINE
from spire_rl.game.content.board_game.cards.clothesline import UPGRADED


def test_clothesline_damages_and_weakens():
    state = new_game(deck=(CLOTHESLINE.key,), cards={CLOTHESLINE.key: CLOTHESLINE}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_weak, result.energy) == (27, 1, 1)


def test_upgraded_clothesline_deals_four_damage():
    assert CLOTHESLINE.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_weak) == (26, 1)


def test_source_clothesline_weak_applies_after_blocked_hit_and_reduces_attack():
    state = new_game(deck=(CLOTHESLINE.key,),
                     cards={CLOTHESLINE.key: CLOTHESLINE}, hand_size=1,
                     enemy_attack=3)
    state.enemy_block = 3
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.enemy_block, played.enemy_weak) == (30, 0, 1)
    after_turn = step(played, EndTurn())
    assert (after_turn.player_hp, after_turn.enemy_weak) == (28, 0)

    for card, damage in ((CLOTHESLINE, 3), (UPGRADED, 4)):
        effects = [token for token in mechanic_tokens(card) if token.kind == 5]
        assert [(token.effect_type, token.target, token.resource, token.amount)
                for token in effects] == [
                    (EffectType.DEAL_DAMAGE, Target.ENEMY,
                     Resource.ENEMY_HP, math.log1p(damage)),
                    (EffectType.APPLY_WEAK, Target.ENEMY,
                     Resource.ENEMY_WEAK, math.log1p(1)),
                ]
