from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, EndTurn, PlayCard, Resource, Target, legal_actions, new_game, step
from spire_rl.game.content.board_game.powers import CONCLUSION, POWERS


APPLY = CardDefinition("conclusion_source", 0, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=CONCLUSION),))
FILLER = CardDefinition("filler", 0, (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),))


def test_conclusion_power_blocks_cards_until_turn_end():
    state = new_game(deck=(), cards={APPLY.key: APPLY, FILLER.key: FILLER},
                     enemy_hp=20, enemy_attack=0)
    state.hand = [APPLY.key, FILLER.key]
    blocked = step(state, PlayCard(0))
    assert not any(isinstance(action, PlayCard) for action in legal_actions(blocked))
    next_turn = step(blocked, EndTurn())
    assert CONCLUSION.key not in next_turn.power_stacks
    next_turn.hand = [FILLER.key]
    assert PlayCard(0) in legal_actions(next_turn)


def test_conclusion_power_is_registered_and_encodes_play_restriction():
    assert POWERS[CONCLUSION.key] is CONCLUSION
    assert any(token.kind == 89 and token.resource == Resource.HAND_CARDS
               for token in mechanic_tokens(CONCLUSION))
