from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Resource, Target


def test_repeated_damage_uses_prior_attacks_and_resolves_each_hit_against_block():
    attack = CardDefinition("attack", 0, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),))
    finisher = CardDefinition("finisher", 0, (
        Effect(EffectType.DEAL_DAMAGE_PER_ATTACK_PLAYED, 1, Target.ENEMY),
    ))
    cards = {card.key: card for card in (attack, finisher)}
    state = new_game(deck=(attack.key, attack.key, finisher.key), cards=cards,
                     hand_size=3, enemy_hp=20)
    state.enemy_block = 2
    for _ in range(2):
        state = step(state, PlayCard(state.hand.index(attack.key)))
    assert (state.enemy_hp, state.enemy_block, state.attacks_played_this_turn) == (20, 0, 2)
    state.player_strength = 1
    result = step(state, PlayCard(state.hand.index(finisher.key)))
    assert (result.enemy_hp, result.attacks_played_this_turn,
            result.cards_played_this_turn) == (16, 3, 3)


def test_zero_previous_attacks_deals_no_damage_but_consumes_attack_statuses():
    finisher = CardDefinition("finisher", 0, (
        Effect(EffectType.DEAL_DAMAGE_PER_ATTACK_PLAYED, 1, Target.ENEMY),
    ))
    state = new_game(deck=(finisher.key,), cards={finisher.key: finisher}, hand_size=1)
    state.player_weak = 1
    state.enemy_vulnerable = 1
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.player_weak, result.enemy_vulnerable) == (
        state.enemy_hp, 0, 0
    )


def test_play_history_resets_on_new_turn_and_effect_is_encoded():
    finisher = CardDefinition("finisher", 0, (
        Effect(EffectType.DEAL_DAMAGE_PER_ATTACK_PLAYED, 1, Target.ENEMY),
    ))
    state = new_game(deck=(finisher.key,), cards={finisher.key: finisher}, hand_size=1,
                     enemy_attack=0)
    played = step(state, PlayCard(0))
    assert (played.cards_played_this_turn, played.attacks_played_this_turn) == (1, 1)
    next_turn = step(played, EndTurn())
    assert (next_turn.cards_played_this_turn, next_turn.attacks_played_this_turn) == (0, 0)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE_PER_ATTACK_PLAYED
               and token.resource == Resource.ATTACKS_PLAYED_THIS_TURN
               for token in mechanic_tokens(finisher))
