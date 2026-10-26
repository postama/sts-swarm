from spire_rl.game import (CardDefinition, ChooseEnemyTarget, Effect, EffectType,
                           EnemyDefinition, OrbDefinition, PlayCard, Target,
                           legal_actions, new_game, step)


CHOSEN_ORB = OrbDefinition("chosen-target-orb", passive_effects=(), evoke_effects=(
    Effect(EffectType.DEAL_DAMAGE, 3, Target.CHOSEN_ENEMY,
           bonus_per_power_played=1),
))
EVOKE_THEN_BLOCK = CardDefinition("evoke-then-block", 0, (
    Effect(EffectType.EVOKE_ORB, 1, Target.CHOSEN_ORB),
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
))


def test_orb_target_choice_resolves_before_next_card_effect():
    enemies = (EnemyDefinition("first", 12, 0), EnemyDefinition("second", 12, 0))
    state = new_game(deck=(), cards={EVOKE_THEN_BLOCK.key: EVOKE_THEN_BLOCK},
                     enemies=enemies)
    state.hand = [EVOKE_THEN_BLOCK.key]
    state.orbs = [CHOSEN_ORB]
    state.powers_played_this_combat = 1

    pending = step(state, PlayCard(0, orb_index=0))
    assert pending.block == 0
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    chosen = step(pending, ChooseEnemyTarget(1))
    assert chosen.block == 2
    assert [enemy.hp for enemy in chosen.enemy_members] == [12, 8]
