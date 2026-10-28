import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, Resource, Target, new_game, step
from spire_rl.game.definitions import DamageKind
from spire_rl.game.content.board_game.cards import CARNAGE
from spire_rl.game.content.board_game.cards.carnage import UPGRADED


def test_carnage_deals_four_damage_and_is_ethereal():
    state = new_game(deck=(CARNAGE.key,), cards={CARNAGE.key: CARNAGE}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (26, 1)
    unplayed = step(state, EndTurn())
    assert unplayed.exhaust_pile == [CARNAGE.key]


def test_upgraded_carnage_deals_six_damage():
    assert CARNAGE.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.enemy_hp == 24


def test_source_carnage_is_normal_attack_and_ethereal_only_when_unplayed():
    state = new_game(deck=(CARNAGE.key,), cards={CARNAGE.key: CARNAGE}, hand_size=1)
    state.player_strength = 1
    state.enemy_block = 2
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.enemy_block) == (27, 0)
    assert played.discard_pile == [CARNAGE.key]
    assert played.exhaust_pile == []

    for card, damage in ((CARNAGE, 4), (UPGRADED, 6)):
        tokens = mechanic_tokens(card)
        assert any(token.kind == 5
                   and token.effect_type == EffectType.DEAL_DAMAGE
                   and token.target == Target.ENEMY
                   and token.resource == Resource.ENEMY_HP
                   and token.damage_kind == DamageKind.NORMAL
                   and token.amount == math.log1p(damage) for token in tokens)
        assert any(token.kind == 9 for token in tokens)
