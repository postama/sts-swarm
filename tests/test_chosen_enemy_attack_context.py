from spire_rl.game import (CardDefinition, ChooseEnemyTarget, Effect, EffectType,
                           PlayCard, Target, new_game, step)


def test_chosen_attack_hit_keeps_card_cost_and_attack_modifiers():
    card = CardDefinition("chosen_attack_context", 0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
        Effect(EffectType.DEAL_DAMAGE, 1, Target.CHOSEN_ENEMY),
    ))
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1,
                     enemy_hp=20)
    state.zero_cost_attack_damage_bonus = 2
    state.player_weak = 1
    state.enemy_vulnerable = 2
    pending = step(state, PlayCard(0))
    assert (pending.enemy_hp, pending.player_weak, pending.enemy_vulnerable) == (17, 1, 2)
    result = step(pending, ChooseEnemyTarget(0))
    assert (result.enemy_hp, result.player_weak, result.enemy_vulnerable) == (14, 0, 1)


def test_lethal_chosen_attack_finishes_card_effects_and_discard():
    card = CardDefinition("chosen-lethal", 0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.CHOSEN_ENEMY),
        Effect(EffectType.DEAL_DAMAGE, 2, Target.CHOSEN_ENEMY),
        Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),
    ))
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1,
                     enemy_hp=2, enemy_attack=0)
    pending = step(state, PlayCard(0))
    result = step(pending, ChooseEnemyTarget(0))

    assert result.winner == "player"
    assert result.block == 3
    assert result.discard_pile == [card.key]
    assert not result.pending_enemy_target_effects
    assert result.pending_card_effect_continuation is None
