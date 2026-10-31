from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CopyDieAbility, EffectType, Trigger, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.relics import (LOADED_DIE, NILRYS_CODEX,
                                                     RELICS, SNECKO_EYE)


def test_snecko_eye_resolves_each_die_range():
    for seed, roll, hand_count, bonus_energy, dazed in (
            (0, 1, 3, 0, 0), (2, 2, 3, 0, 0),
            (4, 3, 1, 1, 0), (6, 4, 1, 1, 0),
            (13, 5, 1, 0, 1), (10, 6, 1, 0, 1)):
        state = new_game(seed=seed, deck=("BGStrike_R",) * 5, cards=CARDS,
                         hand_size=1, relics=(SNECKO_EYE,), enemy_attack=0)
        assert state.enemy_roll == roll
        assert len(state.hand) == hand_count
        assert state.energy == state.max_energy + bonus_energy
        assert state.draw_pile.count("BGDazed") == dazed


def test_snecko_eye_dazed_roll_places_status_on_top_of_draw_pile():
    state = new_game(seed=13, deck=("BGStrike_R",) * 5, cards=CARDS,
                     hand_size=1, relics=(SNECKO_EYE,), enemy_attack=0)
    assert state.enemy_roll == 5
    assert state.draw_pile[-1] == "BGDazed"
    assert len(state.hand) == 1


def test_snecko_eye_wildcard_offers_all_three_outcomes():
    state = new_game(seed=0, deck=(), cards=CARDS,
                     relics=(LOADED_DIE, SNECKO_EYE), enemy_attack=0)
    state.draw_pile = ["BGStrike_R", "BGStrike_R"]
    assert all(CopyDieAbility(1, option) in legal_actions(state)
               for option in range(3))
    drawn = step(state, CopyDieAbility(1, 0))
    energized = step(state, CopyDieAbility(1, 1))
    dazed = step(state, CopyDieAbility(1, 2))
    assert drawn.hand == ["BGStrike_R", "BGStrike_R"]
    assert energized.energy == state.energy + 1
    assert dazed.draw_pile[-1] == "BGDazed"


def test_snecko_eye_two_copy_draws_two():
    state = new_game(seed=1, deck=(), cards=CARDS,
                     relics=(NILRYS_CODEX, SNECKO_EYE), enemy_attack=0)
    state.draw_pile = ["BGStrike_R", "BGStrike_R"]
    assert CopyDieAbility(1, 1) not in legal_actions(state)
    copied = step(state, CopyDieAbility(1))
    assert copied.hand == ["BGStrike_R", "BGStrike_R"]
    assert copied.energy == state.energy


def test_snecko_eye_encoder_preserves_ranges_choices_and_two_copy():
    assert RELICS[SNECKO_EYE.key] is SNECKO_EYE
    tokens = mechanic_tokens(SNECKO_EYE)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    assert sum(t.kind == 31 for t in tokens) == 3
    assert any(t.trigger == Trigger.DIE_COPY_TWO_USED for t in tokens)
    assert sum(t.effect_type == EffectType.DRAW_CARDS for t in tokens) == 3
    assert sum(t.effect_type == EffectType.ADD_TO_DRAW_TOP for t in tokens) == 2
