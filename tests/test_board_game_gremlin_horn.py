from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CopyDieAbility, EffectType, Trigger, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.relics import GREMLIN_HORN, LOADED_DIE, RELICS


def test_gremlin_horn_draws_on_four_and_gains_energy_on_five():
    for seed, roll, hand_size, bonus_energy in ((6, 4, 2, 0), (13, 5, 1, 1),
                                                 (4, 3, 1, 0)):
        state = new_game(seed=seed, deck=("BGStrike_R",) * 5, cards=CARDS,
                         hand_size=1, relics=(GREMLIN_HORN,), enemy_attack=0)
        assert (state.enemy_roll, len(state.hand), state.energy) == (
            roll, hand_size, state.max_energy + bonus_energy)


def test_gremlin_horn_wildcard_copy_offers_draw_or_energy():
    state = new_game(seed=0, deck=(), cards=CARDS,
                     relics=(LOADED_DIE, GREMLIN_HORN), enemy_attack=0)
    state.draw_pile = ["BGStrike_R"]
    assert CopyDieAbility(1, 0) in legal_actions(state)
    assert CopyDieAbility(1, 1) in legal_actions(state)
    drawn = step(state, CopyDieAbility(1, 0))
    energized = step(state, CopyDieAbility(1, 1))
    assert drawn.hand == ["BGStrike_R"]
    assert drawn.energy == state.energy
    assert energized.hand == []
    assert energized.energy == state.energy + 1


def test_gremlin_horn_encoder_marks_two_rolled_effects_and_choice():
    assert RELICS[GREMLIN_HORN.key] is GREMLIN_HORN
    tokens = mechanic_tokens(GREMLIN_HORN)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    assert sum(t.kind == 31 for t in tokens) == 2
    assert sum(t.effect_type == EffectType.DRAW_CARDS for t in tokens) == 2
    assert sum(t.effect_type == EffectType.GAIN_ENERGY for t in tokens) == 2
