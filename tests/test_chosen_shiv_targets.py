from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, ChooseEnemyTarget, Effect,
                           EffectType, EnemyDefinition, PlayCard, Resource,
                           Target, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards.shiv_surrogate import CARD as SHIV


THROW_SHIVS = CardDefinition("test_choose_each_shiv", 0, (
    Effect(EffectType.THROW_ALL_SHIVS, 1, Target.CHOSEN_ENEMY, card=SHIV),
), card_kind=CardKind.ATTACK)


def test_each_spent_shiv_chooses_a_living_enemy_and_keeps_attack_identity():
    state = new_game(deck=(), cards={THROW_SHIVS.key: THROW_SHIVS}, enemies=(
        EnemyDefinition("first", 2, 0), EnemyDefinition("second", 4, 0)))
    state.hand = [THROW_SHIVS.key]
    state.shivs = 2
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))

    first = step(pending, ChooseEnemyTarget(0))
    assert [enemy.hp for enemy in first.enemy_members] == [0, 4]
    assert first.shivs == 1
    assert legal_actions(first) == (ChooseEnemyTarget(1),)

    second = step(first, ChooseEnemyTarget(1))
    assert [enemy.hp for enemy in second.enemy_members] == [0, 2]
    assert second.shivs == 0
    assert second.attacks_played_this_turn == 3
    assert second.cards_played_this_turn == 1

    assert any(token.effect_type == EffectType.THROW_ALL_SHIVS and
               token.target == Target.CHOSEN_ENEMY and
               token.resource == Resource.SHIVS
               for token in mechanic_tokens(THROW_SHIVS))
