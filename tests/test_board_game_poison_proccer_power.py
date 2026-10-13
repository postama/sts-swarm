from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.powers import POISON_PROCCER, POWERS


def test_poison_proccer_source_power_resolves_at_player_end_turn():
    assert POWERS[POISON_PROCCER.key] is POISON_PROCCER
    grant = CardDefinition("grant_source_poison_proccer", 0, (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF,
               power=POISON_PROCCER),
        Effect(EffectType.APPLY_POISON, 3, Target.ENEMY),
    ))
    state = new_game(deck=(), cards={grant.key: grant}, enemy_hp=10,
                     enemy_attack=0)
    state.hand = [grant.key]
    poisoned = step(state, PlayCard(0))
    poisoned.enemy_block = 5
    result = step(poisoned, EndTurn())
    assert (result.enemy_hp, result.enemy_poison) == (7, 3)
    tokens = mechanic_tokens(POISON_PROCCER)
    assert any(token.trigger == Trigger.END_TURN_BEFORE_CARDS for token in tokens)
    assert any(token.kind == 125 for token in tokens)
