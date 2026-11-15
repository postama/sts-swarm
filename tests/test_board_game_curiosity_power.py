from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Resource, Target, new_game, step)
from spire_rl.game.content.board_game.powers import CURIOSITY, POWERS
from spire_rl.game.engine import _resolve


def test_curiosity_counts_powers_in_play_without_granting_strength():
    assert POWERS[CURIOSITY.key] is CURIOSITY
    grant = CardDefinition("grant_curiosity_fixture", 0, (
        Effect(EffectType.APPLY_POWER, 2, Target.ENEMY, power=CURIOSITY),
    ))
    skill = CardDefinition("curiosity_skill_fixture", 0, ())
    power_card = CardDefinition("curiosity_power_fixture", 0, (), power=True)
    state = new_game(deck=(), cards={card.key: card for card in
                                     (grant, skill, power_card)}, enemy_hp=100)
    state.hand = [grant.key, skill.key, power_card.key]
    state.enemy_strength = 7
    active = step(state, PlayCard(0))
    after_skill = step(active, PlayCard(0))
    assert after_skill.enemy_strength == 7
    after_power = step(after_skill, PlayCard(0))
    assert after_power.enemy_strength == 7
    assert after_power.enemy_power_stacks[CURIOSITY.key] == 2
    assert after_power.active_powers == [power_card.key]
    attacked = step(after_power, EndTurn())
    assert attacked.player_hp == state.player_hp - 16
    tokens = mechanic_tokens(CURIOSITY)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.resource == Resource.PLAYER_POWERS_IN_PLAY
               and token.amount > 0 for token in tokens)
    assert SemanticEntityEncoder()(CURIOSITY).shape == (64,)


def test_curiosity_two_power_cards_scale_damage_beyond_strength_cap():
    power_card = CardDefinition("curiosity-second-power", 0, (), power=True)
    state = new_game(deck=(), cards={power_card.key: power_card},
                     enemy_attack=1)
    state.hand = [power_card.key, power_card.key]
    state.enemy_strength = 8
    _resolve(state, Effect(EffectType.APPLY_POWER, 2, Target.ENEMY,
                           power=CURIOSITY))
    first = step(state, PlayCard(0))
    second = step(first, PlayCard(0))
    assert (first.active_powers, second.active_powers) == (
        [power_card.key], [power_card.key, power_card.key])
    assert second.enemy_strength == 8
    attacked = step(second, EndTurn())
    assert attacked.player_hp == state.player_hp - 13
