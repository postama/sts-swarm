from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Resource, Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.powers import DEVOTION, POWERS


SOURCE = CardDefinition("devotion_power_source", 0, (
    Effect(EffectType.APPLY_TIMED_POWER, 1, Target.SELF, power=DEVOTION),),
    power=True)
FILLER = CardDefinition("devotion_filler", 0, ())


def test_devotion_power_grants_miracle_and_extra_draw_then_exhausts_source():
    state = new_game(deck=(), cards={SOURCE.key: SOURCE, FILLER.key: FILLER},
                     enemy_hp=20, enemy_attack=0, hand_size=1)
    state.hand = [SOURCE.key]
    state.draw_pile = [FILLER.key, FILLER.key]
    played = step(state, PlayCard(0))
    assert played.miracles == 0
    next_turn = step(played, EndTurn())
    assert (next_turn.miracles, next_turn.hand) == (1, [FILLER.key, FILLER.key])
    assert next_turn.exhaust_pile == [SOURCE.key]
    assert next_turn.timed_power_instances == []


def test_devotion_power_encodes_turn_start_miracle_draw_and_expiry():
    assert POWERS[DEVOTION.key] is DEVOTION
    tokens = mechanic_tokens(DEVOTION)
    assert any(token.trigger == Trigger.TURN_START_AFTER_DRAW for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_MIRACLES
               and token.resource == Resource.MIRACLES for token in tokens)
    assert any(token.effect_type == EffectType.DRAW_CARDS for token in tokens)
    assert any(token.kind == 96 for token in tokens)
