import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, MIND_BLAST


@pytest.mark.parametrize("card,bonus", ((MIND_BLAST, 0),
                                        (MIND_BLAST.upgraded(), 1)))
def test_mind_blast_uses_other_cards_in_hand_at_play_time(card, bonus):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = ["BGDefend_R", card.key, "BGStrike_R"]
    played = step(state, PlayCard(1))
    assert played.enemy_hp == state.enemy_hp - (2 + bonus)
    assert played.energy == state.energy - 2


def test_mind_blast_applies_strength_and_vulnerable_to_hand_damage():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [MIND_BLAST.key, "BGDefend_R"]
    state.player_strength = 1
    state.enemy_vulnerable = 1
    played = step(state, PlayCard(0))
    assert played.enemy_hp == state.enemy_hp - 4
    assert played.enemy_vulnerable == 0


def test_mind_blast_encoder_exposes_hand_count_and_upgrade_bonus():
    for card, bonus in ((MIND_BLAST, 0), (MIND_BLAST.upgraded(), 1)):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.DEAL_DAMAGE_EQUAL_HAND_SIZE and
                   token.resource == Resource.HAND_CARDS and
                   token.amount == math.log1p(bonus) for token in tokens)


def test_mind_blast_counts_no_other_cards_and_respects_block():
    for card, remaining_block in ((MIND_BLAST, 1),
                                  (MIND_BLAST.upgraded(), 0)):
        state = new_game(deck=(), cards=CARDS)
        state.hand = [card.key]
        state.enemy_block = 1
        result = step(state, PlayCard(0))
        assert result.enemy_hp == state.enemy_hp
        assert result.enemy_block == remaining_block
