"""Card-play reactions wait until an attack's target has been chosen."""

from spire_rl.game import (CardDefinition, CardKind, ChooseEnemyTarget,
                           Effect, EffectType, EnemyDefinition, PlayCard,
                           RelicDefinition, Target, Trigger, TriggeredEffect,
                           new_game, step)


CHOSEN_ATTACK = CardDefinition("test-chosen-attack", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.CHOSEN_ENEMY),
), card_kind=CardKind.ATTACK)
AFTER_CARD = RelicDefinition("test-after-card", (
    TriggeredEffect(Trigger.CARD_PLAYED, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    )),
))


def test_card_play_trigger_waits_for_chosen_enemy_damage():
    state = new_game(deck=(), cards={CHOSEN_ATTACK.key: CHOSEN_ATTACK},
                     relics=(AFTER_CARD,), enemy_attack=0,
                     enemies=(EnemyDefinition("left", 5, 0),
                              EnemyDefinition("right", 5, 0)))
    state.hand = [CHOSEN_ATTACK.key]
    pending = step(state, PlayCard(0))
    assert pending.block == 0
    assert pending.pending_card_play_triggers is not None
    chosen = step(pending, ChooseEnemyTarget(1))
    assert chosen.enemy_members[1].hp == 4
    assert chosen.block == 1
    assert chosen.pending_card_play_triggers is None
