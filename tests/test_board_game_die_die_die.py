from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EnemyDefinition, PlayCard, Resource,
                           new_game, step)
from spire_rl.game.content.board_game.cards import DIE_DIE_DIE
from spire_rl.game.content.board_game.cards.die_die_die import UPGRADED
from spire_rl.game.definitions import Target


def test_die_die_die_damages_all_enemies_and_exhausts():
    assert DIE_DIE_DIE.effects[0].target == Target.ALL_ENEMIES
    state = new_game(deck=(DIE_DIE_DIE.key,), cards={DIE_DIE_DIE.key: DIE_DIE_DIE}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.exhaust_pile) == (27, [DIE_DIE_DIE.key])


def test_upgraded_die_die_die_deals_four():
    assert DIE_DIE_DIE.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    assert step(state, PlayCard(0)).enemy_hp == 26


def test_die_die_die_hits_each_enemy_once_with_normal_attack_scaling():
    for card, damage in ((DIE_DIE_DIE, 3), (UPGRADED, 4)):
        state = new_game(deck=(), cards={card.key: card}, enemies=(
            EnemyDefinition("first", 10, 0), EnemyDefinition("second", 10, 0)))
        state.hand = [card.key]
        state.player_strength = 1
        state.enemy_block = 1
        result = step(state, PlayCard(0))
        assert [enemy.hp for enemy in result.enemy_members] == [
            10 - damage, 10 - damage - 1]
        assert result.exhaust_pile == [card.key]
        assert result.energy == state.energy - 1

        effect = next(token for token in mechanic_tokens(card)
                      if token.kind == 5 and token.effect_type == EffectType.DEAL_DAMAGE)
        assert effect.target == Target.ALL_ENEMIES
        assert effect.resource == Resource.ENEMY_HP
        assert effect.amount == log1p(damage)
