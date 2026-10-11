from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           PowerDefinition, Resource, Target, legal_actions,
                           new_game, step)


BLOCKER = PowerDefinition("block_card_play_test", (), blocks_card_play=True,
                          expires_after_end_turn=True, max_stacks=1)
APPLY = CardDefinition("apply_blocker", 0, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=BLOCKER),))
ATTACK = CardDefinition("attack_after_blocker", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),))


def test_card_play_blocker_leaves_other_actions_and_expires_after_turn():
    state = new_game(deck=(), cards={APPLY.key: APPLY, ATTACK.key: ATTACK},
                     enemy_hp=20, enemy_attack=0)
    state.hand = [APPLY.key, ATTACK.key]
    blocked = step(state, PlayCard(0))
    assert blocked.power_stacks[BLOCKER.key] == 1
    assert not any(isinstance(action, PlayCard) for action in legal_actions(blocked))
    assert EndTurn() in legal_actions(blocked)
    next_turn = step(blocked, EndTurn())
    assert BLOCKER.key not in next_turn.power_stacks
    next_turn.hand = [ATTACK.key]
    assert PlayCard(0) in legal_actions(next_turn)


def test_card_play_blocker_is_visible_in_power_and_card_encoding():
    assert any(token.kind == 89 and token.resource == Resource.HAND_CARDS
               for token in mechanic_tokens(BLOCKER))
    assert any(token.kind == 89 and token.resource == Resource.HAND_CARDS
               for token in mechanic_tokens(APPLY))
