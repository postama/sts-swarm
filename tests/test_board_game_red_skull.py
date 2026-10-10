from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           PotionDefinition, Resource, Target, Trigger,
                           UsePotion, new_game, step)
from spire_rl.game.content.board_game.relics import RED_SKULL, RELICS


BLANK = CardDefinition("red-skull-drawn", 0, ())
DRAW = PotionDefinition("red-skull-draw", (
    Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
))


def test_red_skull_grants_strength_on_first_real_reshuffle_only():
    state = new_game(deck=(), cards={BLANK.key: BLANK},
                     relics=(RED_SKULL,), potions=(DRAW,), enemy_attack=0)
    state.discard_pile = [BLANK.key]
    first = step(state, UsePotion(0))
    assert (first.player_strength, first.hand) == (1, [BLANK.key])
    second_turn = step(first, EndTurn())
    assert second_turn.player_strength == 1
    assert state.player_strength == 0


def test_red_skull_does_not_fire_when_drawing_without_shuffle():
    state = new_game(deck=(), cards={BLANK.key: BLANK},
                     relics=(RED_SKULL,), potions=(DRAW,), enemy_attack=0)
    state.draw_pile = [BLANK.key]
    assert step(state, UsePotion(0)).player_strength == 0


def test_red_skull_is_registered_with_combat_limit_and_strength():
    assert RELICS[RED_SKULL.key] is RED_SKULL
    tokens = mechanic_tokens(RED_SKULL)
    assert any(t.trigger == Trigger.DRAW_PILE_SHUFFLED for t in tokens)
    assert any(t.effect_type == EffectType.GAIN_STRENGTH for t in tokens)
    assert any(t.resource == Resource.TRIGGER_USES_THIS_COMBAT for t in tokens)
