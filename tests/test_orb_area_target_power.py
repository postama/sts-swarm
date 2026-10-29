import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, Effect, EffectType, EnemyDefinition,
                           PowerDefinition, Resource, Target, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.orbs import LIGHTNING
from spire_rl.game import engine
from spire_rl.game.definitions import OrbDefinition


def test_orb_area_power_changes_damage_target_without_changing_amount(monkeypatch):
    power = PowerDefinition("orb_area_fixture", (), max_stacks=1,
                            orb_damage_all_enemies=LIGHTNING)
    seen = []
    original = engine._resolve

    def capture(state, effect, **kwargs):
        if effect.type == EffectType.DEAL_DAMAGE:
            seen.append((effect.target, effect.amount))
        return original(state, effect, **kwargs)

    monkeypatch.setattr(engine, "_resolve", capture)
    plain = new_game(enemy_hp=10)
    engine._resolve_orb_effects(plain, LIGHTNING, evoke=False)
    assert (seen[-1], plain.enemy_hp) == ((Target.ENEMY, 1), 9)
    powered = new_game(enemy_hp=10)
    powered.player_power_definitions[power.key] = power
    powered.power_stacks[power.key] = 1
    engine._resolve_orb_effects(powered, LIGHTNING, evoke=True)
    assert (seen[-1], powered.enemy_hp) == ((Target.ALL_ENEMIES, 2), 8)
    assert any(token.kind == 124 for token in mechanic_tokens(power))
    assert SemanticEntityEncoder()(power).shape == (64,)


def test_orb_area_power_requires_orb_damage():
    blank = OrbDefinition("blank_orb", (), ())
    with pytest.raises(ValueError):
        PowerDefinition("invalid_area", (), orb_damage_all_enemies=blank)


def test_orb_area_power_accepts_chosen_enemy_orb_damage():
    chosen = OrbDefinition("chosen_orb", (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.CHOSEN_ENEMY),), ())
    power = PowerDefinition("chosen_area", (), orb_damage_all_enemies=chosen)
    assert power.orb_damage_all_enemies is chosen


@pytest.mark.parametrize("evoke,damage", ((False, 1), (True, 2)))
def test_orb_chosen_row_power_targets_only_selected_row(evoke, damage):
    power = PowerDefinition("orb_row_fixture", (), max_stacks=1,
                            orb_damage_chosen_row=LIGHTNING)
    enemies = tuple(EnemyDefinition(f"orb-row-{index}", 10, 0)
                    for index in range(3))
    state = new_game(enemies=enemies, enemy_rows=(0, 1, 1))
    state.player_power_definitions[power.key] = power
    state.power_stacks[power.key] = 1
    engine._resolve_orb_effects(state, LIGHTNING, evoke=evoke)
    assert legal_actions(state) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    resolved = step(state, ChooseEnemyTarget(1))
    assert [enemy.hp for enemy in resolved.enemy_members] == [10, 10 - damage,
                                                               10 - damage]
    assert any(token.kind == 124 and token.target == Target.CHOSEN_ENEMY_ROW
               and token.resource == Resource.ORBS_IN_PLAY
               for token in mechanic_tokens(power))


def test_orb_chosen_row_power_requires_damage_and_excludes_all_enemy_target():
    blank = OrbDefinition("blank_row_orb", (), ())
    with pytest.raises(ValueError):
        PowerDefinition("invalid_row", (), orb_damage_chosen_row=blank)
    with pytest.raises(ValueError):
        PowerDefinition("ambiguous_row", (), orb_damage_chosen_row=LIGHTNING,
                        orb_damage_all_enemies=LIGHTNING)
