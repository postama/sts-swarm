import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardKind, EffectType, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, CLAW, CLAW_2
from spire_rl.game.definitions import CardTag


def test_claw_2_buffs_all_copies_after_each_attack():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [CLAW_2.key, CLAW_2.key]
    first = step(state, PlayCard(0))
    second = step(first, PlayCard(0))
    assert first.enemy_hp == 19
    assert second.enemy_hp == 17
    assert first.card_damage_bonuses[CardTag.CLAW_2] == 1
    assert second.card_damage_bonuses[CardTag.CLAW_2] == 2
    assert CardTag.CLAW_2 not in state.card_damage_bonuses


def test_claw_2_upgrade_shares_combat_bonus_with_base_card():
    upgraded = CLAW_2.upgraded()
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [CLAW_2.key, upgraded.key]
    first = step(state, PlayCard(0))
    second = step(first, PlayCard(0))
    assert second.enemy_hp == 16  # 1, then upgraded 2 + one shared bonus.


def test_claw_2_printed_all_cards_bonus_applies_to_later_copy():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [CLAW_2.key]
    first = step(state, PlayCard(0))
    first.hand = [CLAW_2.key]  # A copy created after the first Claw resolved.
    second = step(first, PlayCard(0))
    assert (first.enemy_hp, second.enemy_hp) == (19, 17)
    assert second.card_damage_bonuses[CardTag.CLAW_2] == 2


def test_claw_2_does_not_mutate_distinct_claw_mechanic():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [CLAW_2.key, CLAW.key]
    first = step(state, PlayCard(0))
    second = step(first, PlayCard(0))
    assert CardTag.CLAW_2 not in CLAW.tags
    assert second.enemy_hp == 17  # BGClaw gains its own bonus from the zero-cost discard.


def test_claw_2_registered_and_exposes_damage_growth_to_encoder():
    assert CARDS[CLAW_2.key] is CLAW_2
    assert CARDS[CLAW_2.upgrade.key] is CLAW_2.upgrade
    for card, damage in ((CLAW_2, 1), (CLAW_2.upgrade, 2)):
        assert card.kind == CardKind.ATTACK
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.DEAL_DAMAGE
                   and token.amount == math.log1p(damage) for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_CARD_DAMAGE_BONUS
                   and token.card_tag == CardTag.CLAW_2
                   and token.amount == math.log1p(1) for token in tokens)
        assert any(token.card_tag == CardTag.CLAW_2 for token in tokens)
