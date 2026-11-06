from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, RAMPAGE


def test_rampage_damage_counts_exhaust_pile_at_resolution():
    state = new_game(deck=(RAMPAGE.key, "BGInjury"), cards=CARDS, hand_size=2)
    state.hand = [RAMPAGE.key]
    state.exhaust_pile = ["BGInjury", "BGInjury"]
    result = step(state, PlayCard(0))
    assert result.enemy_hp == state.enemy_hp - 2
    assert result.exhaust_pile == state.exhaust_pile


def test_rampage_uses_exhaust_count_as_base_attack_damage_before_strength():
    state = new_game(deck=(RAMPAGE.key,), cards=CARDS,
                     enemy_hp=10, enemy_attack=0, hand_size=1)
    state.exhaust_pile = ["BGInjury", "BGInjury"]
    state.player_strength = 1
    result = step(state, PlayCard(0))
    assert result.enemy_hp == 7


def test_upgraded_rampage_exhausts_before_counting_damage():
    card = RAMPAGE.upgraded()
    state = new_game(deck=(card.key, "BGSentinel", "BGInjury"), cards=CARDS, hand_size=3)
    state.hand = [card.key, "BGSentinel", "BGInjury"]
    state.exhaust_pile = ["BGInjury"]
    action = PlayCard(0, hand_indices=(0,))
    assert action in legal_actions(state)
    assert PlayCard(0) not in legal_actions(state)
    result = step(state, action)
    assert result.enemy_hp == state.enemy_hp - 2
    assert result.exhaust_pile == ["BGInjury", "BGSentinel"]
    assert result.energy == state.energy - 1 + 2


def test_rampage_encoder_preserves_exhaust_then_damage_order():
    normal = [token for token in mechanic_tokens(RAMPAGE) if token.effect_type]
    upgraded = [token for token in mechanic_tokens(RAMPAGE.upgraded()) if token.effect_type]
    assert [token.effect_type for token in normal] == [EffectType.DEAL_DAMAGE_EQUAL_EXHAUST_PILE]
    assert [token.effect_type for token in upgraded] == [
        EffectType.EXHAUST_CHOSEN_CARDS, EffectType.DEAL_DAMAGE_EQUAL_EXHAUST_PILE]
    assert upgraded[1].resource == Resource.EXHAUST_PILE_CARDS
