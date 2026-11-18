from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseScryDiscards, Effect, EffectType,
                           EndTurn, PlayCard, Resource, Target, new_game, step)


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


def test_exhaust_scaled_damage_can_snapshot_strength_before_exhaust_triggers():
    attacker = CardDefinition("snapshot-attack", 1, (
        Effect(EffectType.EXHAUST_HAND, 0, Target.SELF),
        Effect(EffectType.DEAL_DAMAGE_PER_HAND_EXHAUSTED, 1, Target.ENEMY,
               snapshot_before_effects=True),
    ))
    strength_card = CardDefinition("strength-on-exhaust", 0, (),
                                   on_exhaust_effects=(Effect(EffectType.GAIN_STRENGTH, 2, Target.SELF),))
    cards = {card.key: card for card in (attacker, strength_card)}
    state = new_game(deck=(attacker.key, strength_card.key), cards=cards, hand_size=2)
    state.hand = [attacker.key, strength_card.key]
    result = step(state, PlayCard(0))
    assert result.player_strength == 2
    assert result.enemy_hp == state.enemy_hp - 1
    assert mechanic_tokens(attacker)[-1].snapshot_before_effects == 1


def test_non_attack_exhaust_count_and_block_snapshot_dexterity():
    blocker = CardDefinition("snapshot-block", 1, (
        Effect(EffectType.EXHAUST_NON_ATTACK_HAND, 0, Target.SELF),
        Effect(EffectType.GAIN_BLOCK_PER_HAND_EXHAUSTED, 2, Target.SELF,
               snapshot_before_effects=True),
    ))
    attack = CardDefinition("retained-attack", 0, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),))
    dex_card = CardDefinition("dex-on-exhaust", 0, (),
                              on_exhaust_effects=(Effect(EffectType.GAIN_DEXTERITY, 3, Target.SELF),))
    filler = CardDefinition("non-attack-filler", 0, ())
    cards = {card.key: card for card in (blocker, attack, dex_card, filler)}
    state = new_game(deck=tuple(cards), cards=cards, hand_size=4)
    state.hand = [blocker.key, attack.key, dex_card.key, filler.key]
    result = step(state, PlayCard(0))
    assert result.hand == [attack.key]
    assert result.exhaust_pile == [dex_card.key, filler.key]
    assert result.last_hand_exhaust_count == 2
    assert result.player_dexterity == 3
    assert result.block == 4
    assert mechanic_tokens(blocker)[-1].resource == Resource.HAND_CARDS_EXHAUSTED


def test_block_snapshot_keeps_starting_dexterity_across_two_choices():
    inspect = Effect(EffectType.SCRY, 1, Target.SELF)
    card = CardDefinition("inspect-and-block", 0, (
        Effect(EffectType.GAIN_DEXTERITY, 3, Target.SELF),
        inspect,
        inspect,
        Effect(EffectType.EXHAUST_HAND, 0, Target.SELF),
        Effect(EffectType.GAIN_BLOCK_PER_HAND_EXHAUSTED, 2, Target.SELF,
               snapshot_before_effects=True),
    ))
    state = new_game(deck=(), cards={card.key: card, FILLER.key: FILLER},
                     enemy_attack=0)
    state.hand = [card.key, FILLER.key]
    state.draw_pile = [FILLER.key]

    first_choice = step(state, PlayCard(0))
    second_choice = step(first_choice, ChooseScryDiscards(()))
    assert second_choice.pending_scry_cards
    assert second_choice.block == 0
    resolved = step(second_choice, ChooseScryDiscards(()))
    assert resolved.player_dexterity == 3
    assert resolved.block == 2


def test_exhaust_scaled_damage_uses_count_from_before_the_choice():
    card = CardDefinition("exhaust-then-inspect", 1, (
        ATTACK.effects[0],
        Effect(EffectType.SCRY, 1, Target.SELF),
        ATTACK.effects[1],
    ))
    state = new_game(deck=(), cards={card.key: card, FILLER.key: FILLER},
                     enemy_attack=0)
    state.hand = [card.key, FILLER.key, FILLER.key]
    state.draw_pile = [FILLER.key]
    state.enemy_block = 1

    pending = step(state, PlayCard(0))
    assert pending.last_hand_exhaust_count == 2
    resolved = step(pending, ChooseScryDiscards(()))
    assert resolved.enemy_block == 0
    assert resolved.enemy_hp == state.enemy_hp - 1
    assert step(resolved, EndTurn()).last_hand_exhaust_count == 0
