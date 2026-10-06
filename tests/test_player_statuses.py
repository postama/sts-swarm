from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, PotionDefinition, Target
from spire_rl.game.actions import UsePotion


def test_player_weak_reduces_next_attack_card_then_expires():
    strike = CardDefinition("strike", 0, (Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),))
    state = new_game(deck=(strike.key,), cards={strike.key: strike}, hand_size=1)
    state.player_weak = 1
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.player_weak) == (28, 0)


def test_player_vulnerable_doubles_next_enemy_attack_then_expires():
    state = new_game(enemy_attack=2)
    state.player_vulnerable = 1
    result = step(state, EndTurn())
    assert (result.player_hp, result.player_vulnerable) == (26, 0)


def test_opposing_weak_and_vulnerable_cancel_per_attack():
    strike = CardDefinition("strike", 0, (Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),))
    state = new_game(deck=(strike.key,), cards={strike.key: strike},
                     enemy_attack=3, hand_size=1)
    state.player_weak = 1
    state.enemy_vulnerable = 1
    after_card = step(state, PlayCard(0))
    assert (after_card.enemy_hp, after_card.player_weak, after_card.enemy_vulnerable) == (27, 0, 0)
    after_card.enemy_weak = 1
    after_card.player_vulnerable = 1
    after_enemy = step(after_card, EndTurn())
    assert (after_enemy.player_hp, after_enemy.enemy_weak, after_enemy.player_vulnerable) == (27, 0, 0)


def test_clear_effects_remove_player_debuffs():
    potion = PotionDefinition("cleanse", (
        Effect(EffectType.CLEAR_WEAK, 0, Target.PLAYER),
        Effect(EffectType.CLEAR_VULNERABLE, 0, Target.PLAYER),
    ))
    state = new_game(potions=(potion,))
    state.player_weak = 2
    state.player_vulnerable = 3
    result = step(state, UsePotion(0))
    assert (result.player_weak, result.player_vulnerable) == (0, 0)
