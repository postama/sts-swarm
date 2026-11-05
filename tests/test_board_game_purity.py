from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, PURITY


def test_purity_can_exhaust_zero_through_limit_then_itself():
    for card, count in ((PURITY, 3), (PURITY.upgraded(), 5)):
        state = new_game(deck=(card.key,) + ("BGInjury",) * count,
                         cards=CARDS, hand_size=count + 1)
        state.hand = [card.key] + ["BGInjury"] * count
        assert PlayCard(0) in legal_actions(state)
        assert PlayCard(0, hand_indices=tuple(range(count))) in legal_actions(state)
        none = step(state, PlayCard(0))
        assert none.exhaust_pile == [card.key]
        assert none.hand == ["BGInjury"] * count
        all_cards = step(state, PlayCard(0, hand_indices=tuple(range(count))))
        assert all_cards.exhaust_pile == ["BGInjury"] * count + [card.key]
        assert all_cards.hand == []
        assert all_cards.energy == state.energy


def test_purity_exhausted_sentinel_triggers_its_energy_effect():
    state = new_game(deck=(PURITY.key, "BGSentinel"), cards=CARDS, hand_size=2)
    state.hand = [PURITY.key, "BGSentinel"]
    result = step(state, PlayCard(0, hand_indices=(0,)))
    assert result.exhaust_pile == ["BGSentinel", PURITY.key]
    assert result.energy == state.energy + 2


def test_purity_encoder_records_maximum_choice_and_self_exhaust():
    base = mechanic_tokens(PURITY)
    upgraded = mechanic_tokens(PURITY.upgraded())
    base_effect = next(t for t in base if t.effect_type)
    upgrade_effect = next(t for t in upgraded if t.effect_type)
    assert base_effect.effect_type == upgrade_effect.effect_type == EffectType.EXHAUST_CHOSEN_CARDS
    assert upgrade_effect.amount > base_effect.amount
    assert base_effect.min_chosen_cards == upgrade_effect.min_chosen_cards == 0
    assert any(t.kind == 7 for t in base)
    assert any(t.kind == 7 for t in upgraded)


def test_base_purity_cannot_exhaust_more_than_three_other_cards():
    state = new_game(deck=(), cards=CARDS)
    state.hand = [PURITY.key] + ["BGInjury"] * 4
    assert PlayCard(0, hand_indices=(0, 1, 2, 3)) not in legal_actions(state)
    result = step(state, PlayCard(0, hand_indices=(0, 1, 2)))
    assert result.hand == ["BGInjury"]
    assert result.exhaust_pile == ["BGInjury"] * 3 + [PURITY.key]
