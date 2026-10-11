from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, EndTurn, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.powers import ESTABLISHMENT, POWERS


APPLY = CardDefinition("establishment_source", 0, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=ESTABLISHMENT),))


def test_establishment_stacks_become_active_after_turn_end():
    state = new_game(deck=(), cards={APPLY.key: APPLY}, enemy_hp=20, enemy_attack=0)
    state.hand = [APPLY.key]
    applied = step(state, PlayCard(0))
    assert applied.pending_power_stacks[ESTABLISHMENT.key] == 2
    assert applied.power_stacks.get(ESTABLISHMENT.key, 0) == 0
    next_turn = step(applied, EndTurn())
    assert next_turn.power_stacks[ESTABLISHMENT.key] == 2


def test_establishment_is_registered_and_encodes_discount_and_delay():
    assert POWERS[ESTABLISHMENT.key] is ESTABLISHMENT
    tokens = mechanic_tokens(ESTABLISHMENT)
    assert any(token.kind == 90 for token in tokens)
    assert any(token.kind == 91 and token.resource == Resource.ENERGY for token in tokens)
