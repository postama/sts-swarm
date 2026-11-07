import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EnemyDefinition,
                           PlayCard, Resource, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, CONSECRATE
from spire_rl.game.content.board_game.cards.consecrate import UPGRADED
from spire_rl.game.definitions import Target


def test_consecrate_is_free_area_attack():
    assert CONSECRATE.effects[0].target == Target.CHOSEN_ENEMY_ROW
    state = new_game(deck=(CONSECRATE.key,), cards={CONSECRATE.key: CONSECRATE}, hand_size=1)
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    result = step(pending, ChooseEnemyTarget(0))
    assert (result.enemy_hp, result.energy) == (29, 3)


def test_upgraded_consecrate_deals_two():
    assert CONSECRATE.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    assert step(step(state, PlayCard(0)), ChooseEnemyTarget(0)).enemy_hp == 28


def test_consecrate_hits_chosen_row_and_boss_elsewhere():
    enemies = tuple(EnemyDefinition(f"consecrate-{index}", 5, 0)
                    for index in range(4))
    for card, damage in ((CONSECRATE, 1), (UPGRADED, 2)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                         enemies=enemies, enemy_rows=(0, 1, 1, 2),
                         boss_enemy_index=3)
        pending = step(state, PlayCard(0))
        assert legal_actions(pending) == (
            ChooseEnemyTarget(0), ChooseEnemyTarget(1), ChooseEnemyTarget(3))
        chosen = step(pending, ChooseEnemyTarget(1))
        assert [member.hp for member in chosen.enemy_members] == [
            5, 5 - damage, 5 - damage, 5 - damage]
        assert chosen.energy == state.energy


def test_consecrate_encoder_keeps_row_target_and_damage_magnitude():
    for card, damage in ((CONSECRATE, 1), (UPGRADED, 2)):
        assert CARDS[card.key] is card
        assert card.cost == 0
        effect = next(token for token in mechanic_tokens(card) if token.kind == 5)
        assert effect.effect_type == EffectType.DEAL_DAMAGE
        assert effect.target == Target.CHOSEN_ENEMY_ROW
        assert effect.resource == Resource.ENEMY_HP
        assert effect.amount == math.log1p(damage)
