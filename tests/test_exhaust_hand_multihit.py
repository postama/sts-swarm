from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard, Resource,
                           Target, new_game, step)


ATTACK = CardDefinition("exhaust-hand-attack", 1, (
    Effect(EffectType.EXHAUST_HAND, 0, Target.SELF),
    Effect(EffectType.DEAL_DAMAGE_PER_HAND_EXHAUSTED, 1, Target.ENEMY),
), exhaust=True)
FILLER = CardDefinition("exhaust-hand-filler", 0, ())


def test_exhaust_hand_damage_counts_other_cards_and_respects_block_per_hit():
    cards = {card.key: card for card in (ATTACK, FILLER)}
    state = new_game(deck=(ATTACK.key, FILLER.key, FILLER.key),
                     cards=cards, hand_size=3)
    state.hand = [ATTACK.key, FILLER.key, FILLER.key]
    state.enemy_block = 1
    result = step(state, PlayCard(0))
    assert result.enemy_hp == state.enemy_hp - 1
    assert result.exhaust_pile == [FILLER.key, FILLER.key, ATTACK.key]
    assert result.last_hand_exhaust_count == 2


def test_exhaust_count_resets_between_actions():
    cards = {card.key: card for card in (ATTACK, FILLER)}
    state = new_game(deck=(ATTACK.key, FILLER.key), cards=cards, hand_size=2)
    state.hand = [ATTACK.key, FILLER.key]
    after_attack = step(state, PlayCard(0))
    after_turn = step(after_attack, EndTurn())
    assert after_turn.last_hand_exhaust_count == 0


def test_exhaust_scaled_damage_is_separate_hits_for_curl_up():
    cards = {card.key: card for card in (ATTACK, FILLER)}
    state = new_game(deck=(ATTACK.key, FILLER.key, FILLER.key),
                     cards=cards, hand_size=3)
    state.hand = [ATTACK.key, FILLER.key, FILLER.key]
    state.enemy_curl_up = 1
    result = step(state, PlayCard(0))
    assert result.enemy_hp == state.enemy_hp - 1
    assert result.enemy_curl_up == 0


def test_exhaust_scaled_hits_are_typed_model_inputs():
    tokens = mechanic_tokens(ATTACK)
    assert [token.effect_type for token in tokens if token.effect_type] == [
        EffectType.EXHAUST_HAND, EffectType.DEAL_DAMAGE_PER_HAND_EXHAUSTED]
    assert any(token.resource == Resource.HAND_CARDS_EXHAUSTED
               and token.amount > 0 for token in tokens)
