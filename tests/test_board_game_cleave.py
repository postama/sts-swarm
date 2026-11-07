import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EnemyDefinition,
                           PlayCard, Resource, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, CLEAVE
from spire_rl.game.definitions import Target


def test_cleave_deals_two_to_chosen_row():
    state = new_game(deck=(CLEAVE.key,), cards=CARDS, hand_size=1)
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    result = step(pending, ChooseEnemyTarget(0))
    assert (result.enemy_hp, result.energy) == (28, 2)
    assert CLEAVE.effects[0].target == Target.CHOSEN_ENEMY_ROW


def test_upgraded_cleave_deals_three():
    upgraded = CLEAVE.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(step(state, PlayCard(0)), ChooseEnemyTarget(0))
    assert result.enemy_hp == 27


def test_cleave_damages_only_the_chosen_enemy_row():
    enemies = tuple(EnemyDefinition(f"cleave-{index}", 6, 0) for index in range(3))
    for card, damage in ((CLEAVE, 2), (CLEAVE.upgraded(), 3)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                         enemies=enemies, enemy_rows=(0, 1, 1))
        pending = step(state, PlayCard(0))
        assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
        chosen = step(pending, ChooseEnemyTarget(1))
        assert [member.hp for member in chosen.enemy_members] == [6, 6 - damage, 6 - damage]
        assert [member.hp for member in state.enemy_members] == [6, 6, 6]


def test_cleave_encoder_preserves_chosen_row_damage_and_upgrade_magnitude():
    for card, damage in ((CLEAVE, 2), (CLEAVE.upgraded(), 3)):
        assert CARDS[card.key] is card
        effect = next(token for token in mechanic_tokens(card) if token.kind == 5)
        assert effect.effect_type == EffectType.DEAL_DAMAGE
        assert effect.target == Target.CHOSEN_ENEMY_ROW
        assert effect.resource == Resource.ENEMY_HP
        assert effect.amount == math.log1p(damage)
