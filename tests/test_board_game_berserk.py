import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseEnemyTarget, EnemyDefinition,
                           PlayCard, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import BERSERK, CARDS
from spire_rl.game.definitions import EffectType, Trigger


EXHAUST = CardDefinition("test-exhaust", 0, (), exhaust=True)


def test_berserk_and_upgrade_damage_per_exhaust_after_block():
    for card, damage in ((BERSERK, 1), (BERSERK.upgrade, 2)):
        assert CARDS[card.key] is card
        cards = {card.key: card, EXHAUST.key: EXHAUST}
        state = new_game(deck=(card.key, EXHAUST.key), cards=cards, hand_size=2,
                         enemy_hp=10)
        applied = step(state, PlayCard(state.hand.index(card.key)))
        assert applied.power_stacks == {"BGBerserk": damage}
        applied.enemy_block = 1
        pending = step(applied, PlayCard(applied.hand.index(EXHAUST.key)))
        assert legal_actions(pending) == (ChooseEnemyTarget(0),)
        after = step(pending, ChooseEnemyTarget(0))
        assert (after.enemy_hp, after.enemy_block) == (10 - (damage - 1), 0)
        assert after.exhaust_pile == [EXHAUST.key]
        assert state.enemy_hp == 10


def test_berserk_card_encodes_power_triggered_damage():
    for card, stacks in ((BERSERK, 1), (BERSERK.upgrade, 2)):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_POWER
                   and token.amount == math.log1p(stacks) for token in tokens)
        assert any(token.trigger == Trigger.CARD_EXHAUST for token in tokens)
        assert any(token.effect_type == EffectType.DEAL_DAMAGE for token in tokens)


def test_berserk_exhaust_damage_chooses_one_row():
    cards = {BERSERK.key: BERSERK, EXHAUST.key: EXHAUST}
    enemies = tuple(EnemyDefinition(f"berserk-row-{index}", 5, 0)
                    for index in range(3))
    state = new_game(deck=(BERSERK.key, EXHAUST.key), cards=cards,
                     hand_size=2, enemies=enemies, enemy_rows=(0, 1, 1))
    applied = step(state, PlayCard(state.hand.index(BERSERK.key)))
    pending = step(applied, PlayCard(applied.hand.index(EXHAUST.key)))
    assert [member.hp for member in pending.enemy_members] == [5, 5, 5]
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    selected = step(pending, ChooseEnemyTarget(1))
    assert [member.hp for member in selected.enemy_members] == [5, 4, 4]
