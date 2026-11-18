import math

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, ChooseScryDiscards, Effect, EffectType, PlayCard,
                           Resource, Target, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.powers import AFTER_IMAGE
from spire_rl.game.content.board_game.relics import SHIVS
from spire_rl.game.engine import _resolve


STORM = CardDefinition("test_discard_to_shivs", 0, (
    Effect(EffectType.DISCARD_ANY_HAND, 99, Target.SELF),
    Effect(EffectType.GAIN_SHIV, 0, Target.SELF, per_hand_discard=1),
), card_kind=CardKind.SKILL)
CONCENTRATE = CardDefinition("test_discard_to_energy", 0, (
    Effect(EffectType.DISCARD_ANY_HAND, 99, Target.SELF),
    Effect(EffectType.GAIN_ENERGY, 1, Target.SELF, per_hand_discard=1),
), card_kind=CardKind.SKILL)


def test_any_subset_discard_gains_shivs_and_triggers_after_image_once():
    cards = {**CARDS, STORM.key: STORM}
    state = new_game(deck=(), cards=cards, enemy_attack=0)
    state.hand = [STORM.key, "BGStrike_G", "BGTactician"]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF,
                           power=AFTER_IMAGE))
    assert PlayCard(0, hand_indices=()) in legal_actions(state)
    assert PlayCard(0, hand_indices=(0, 1)) in legal_actions(state)
    empty = step(state, PlayCard(0, hand_indices=()))
    assert (empty.shivs, empty.block, empty.relics) == (0, 0, ())
    discarded = step(state, PlayCard(0, hand_indices=(0, 1)))
    assert (discarded.shivs, discarded.block, discarded.relics) == (2, 1, (SHIVS,))
    assert (discarded.energy, discarded.discard_pile, discarded.exhaust_pile) == (
        state.energy + 2, ["BGStrike_G", STORM.key], ["BGTactician"])
    assert discarded.cards_discarded_this_turn == 2


def test_discard_count_can_scale_energy_gain_and_is_encoded():
    cards = {**CARDS, CONCENTRATE.key: CONCENTRATE}
    state = new_game(deck=(), cards=cards, enemy_attack=0)
    state.hand = [CONCENTRATE.key, "BGStrike_G"]
    used = step(state, PlayCard(0, hand_indices=(0,)))
    assert (used.energy, used.last_hand_discard_count, used.hand) == (
        state.energy + 2, 1, [])
    tokens = mechanic_tokens(CONCENTRATE)
    assert any(token.effect_type == EffectType.DISCARD_ANY_HAND and
               token.resource == Resource.HAND_CARDS for token in tokens)
    assert any(token.resource == Resource.HAND_CARDS_DISCARDED and
               token.amount == math.log1p(1) for token in tokens)
    assert SemanticEntityEncoder()(CONCENTRATE).shape == (64,)


def test_discard_scaled_energy_uses_count_from_before_the_choice():
    card = CardDefinition("discard-then-inspect", 0, (
        CONCENTRATE.effects[0],
        Effect(EffectType.SCRY, 1, Target.SELF),
        CONCENTRATE.effects[1],
    ))
    filler = CardDefinition("filler", 0, ())
    state = new_game(deck=(), cards={card.key: card, filler.key: filler},
                     enemy_attack=0)
    state.hand = [card.key, filler.key]
    state.draw_pile = [filler.key]

    pending = step(state, PlayCard(0, hand_indices=(0,)))
    assert pending.last_hand_discard_count == 1
    resolved = step(pending, ChooseScryDiscards(()))
    assert resolved.energy == state.energy + 2
