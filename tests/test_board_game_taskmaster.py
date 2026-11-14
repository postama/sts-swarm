from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.enemies import TASKMASTER, TASKMASTER_VARIANTS
from spire_rl.game.content.board_game.enemies.taskmaster import make_taskmaster


def test_base_taskmaster_attacks_and_gains_strength_every_turn():
    state = new_game(deck=(), enemy=TASKMASTER)
    assert (state.enemy_hp, state.enemy_attack) == (13, 1)
    for hp, strength, next_attack in ((29, 1, 2), (27, 2, 3), (24, 3, 4)):
        state = step(state, EndTurn())
        assert (state.player_hp, state.enemy_strength, state.enemy_attack) == (
            hp, strength, next_attack)


def test_ascended_taskmaster_adds_dazed_after_opening_turn():
    state = new_game(deck=(), cards=CARDS, enemy=make_taskmaster(2))
    assert (state.enemy_hp, state.enemy_attack) == (15, 1)
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_attack, state.enemy_strength) == (29, 0, 0)
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_attack, state.enemy_strength,
            state.hand.count("BGDazed")) == (29, 0, 1, 2)
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_attack, state.enemy_strength,
            state.hand.count("BGDazed")) == (29, 0, 2, 2)


def test_ascension_one_taskmaster_uses_printed_non_damage_later_move():
    state = new_game(deck=(), cards=CARDS, enemy=make_taskmaster(1))
    opened = step(state, EndTurn())
    later = step(opened, EndTurn())

    assert (opened.player_hp, opened.enemy_attack) == (29, 0)
    assert (later.player_hp, later.enemy_strength,
            later.hand.count("BGDazed")) == (29, 1, 2)
    later_effects = make_taskmaster(1).scripted_moves[1].effects
    assert [effect.type for effect in later_effects] == [
        EffectType.ADD_TO_DRAW_TOP, EffectType.GAIN_STRENGTH]


def test_ascension_twelve_starts_with_dazed_and_strength():
    state = new_game(deck=(), cards=CARDS, enemy=make_taskmaster(12))
    assert (state.enemy_hp, state.enemy_attack) == (16, 0)
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_attack, state.enemy_strength,
            state.hand.count("BGDazed")) == (30, 0, 1, 1)


def test_taskmaster_variants_are_semantically_encoded():
    assert {enemy.key for enemy in TASKMASTER_VARIANTS} == {
        "BGSlaverBoss", "BGSlaverBoss_a1", "BGSlaverBoss_a2", "BGSlaverBoss_a12"}
    for enemy in TASKMASTER_VARIANTS:
        tokens = mechanic_tokens(enemy)
        assert any(t.kind == 23 for t in tokens)
        assert all(t.target == Target.ALL_PLAYERS for t in tokens
                   if t.effect_type in (EffectType.DEAL_DAMAGE,
                                        EffectType.ADD_TO_DRAW_TOP))
    assert not any(t.effect_type == EffectType.DEAL_DAMAGE
                   for t in mechanic_tokens(make_taskmaster(12)))
    assert sum(effect.type == EffectType.ADD_TO_DRAW_TOP
               and effect.amount == 2
               for effect in make_taskmaster(1).scripted_moves[1].effects) == 1
    assert any(t.effect_type == EffectType.ADD_TO_DRAW_TOP
               for t in mechanic_tokens(make_taskmaster(12)))
