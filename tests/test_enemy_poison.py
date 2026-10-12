import math

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Resource, Target, Trigger


def test_poison_caps_at_thirty_and_damages_through_block_each_turn():
    card = CardDefinition("poison", 0, (Effect(EffectType.APPLY_POISON, 31, Target.ENEMY),))
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1,
                     enemy_hp=100, enemy_attack=0)
    applied = step(state, PlayCard(0))
    assert applied.enemy_poison == 30
    applied.enemy_block = 10
    once = step(applied, EndTurn())
    assert (once.enemy_hp, once.enemy_poison) == (70, 30)
    twice = step(once, EndTurn())
    assert (twice.enemy_hp, twice.enemy_poison) == (40, 30)


def test_poison_can_win_before_enemy_attack():
    card = CardDefinition("poison", 0, (Effect(EffectType.APPLY_POISON, 2, Target.ENEMY),))
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1,
                     player_hp=1, enemy_hp=2, enemy_attack=5)
    applied = step(state, PlayCard(0))
    won = step(applied, EndTurn())
    assert (won.winner, won.player_hp) == ("player", 1)


def test_poison_model_input_exposes_delayed_hp_loss_and_token_cap():
    card = CardDefinition("poison", 0, (
        Effect(EffectType.APPLY_POISON, 2, Target.ENEMY),
    ))
    tokens = mechanic_tokens(card)
    assert any(token.kind == 117 and token.effect_type == EffectType.LOSE_HP
               and token.target == Target.ENEMY
               and token.trigger == Trigger.END_TURN_BEFORE_CARDS
               and token.resource == Resource.ENEMY_POISON for token in tokens)
    assert any(token.kind == 118 and token.resource == Resource.ENEMY_POISON
               and token.amount == math.log1p(30) for token in tokens)
    assert SemanticEntityEncoder()(card).shape == (64,)
