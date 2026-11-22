"""Parameterized manually activated Powers and their unused end-turn offers."""
import json
from itertools import product
from pathlib import Path
from unittest.mock import patch
from spire_rl.game import Effect, EffectType, PowerDefinition, Target, UsePower, EndTurn, legal_actions, new_game, step
from spire_rl.game.engine import _resolve
from spire_rl.game.rng import RNG


def fixtures(*, limits=(1, 2), stack_values=(1, 3)):
    cases = []
    for limit, stacks, energy, seed in product(limits, stack_values, (0, 5, 6), (0, 42)):
        power = PowerDefinition('active', (), active_effects=(Effect(EffectType.GAIN_ENERGY, 1, Target.SELF),),
                                active_uses_per_turn=limit, auto_activate_at_end_turn=True, active_scales_with_stacks=True)
        for uses in range(limit + 1):
            state = new_game(deck=(), cards={}, enemy_hp=100, enemy_attack=0)
            state.energy, state.rng = energy, RNG(seed)
            _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=power))
            checkpoints = []
            def snapshot(s):
                return {'energy': s.energy, 'used': s.power_uses_this_turn.get(power.key, 0),
                        'available': UsePower(power.key) in legal_actions(s), 'rng_state': s.rng.state}
            for _ in range(uses):
                state = step(state, UsePower(power.key))
                checkpoints.append(snapshot(state))
            before_end = snapshot(state)
            with patch('spire_rl.game.engine._resolve_end_turn_events'):
                after = step(state, EndTurn())
            cases.append({'limit': limit, 'stacks': stacks, 'energy': energy, 'seed': seed, 'uses': uses,
                          'manual': checkpoints, 'before_end': before_end, 'after_end': snapshot(after)})
    return {'schema_version': 1, 'reference': 'actual step/UsePower/EndTurn; end-turn continuation mocked after unused activation', 'cases': cases}


if __name__ == '__main__':
    destination = Path(__file__).resolve().parents[1] / 'elixir/test/fixtures/active_powers.json'
    destination.write_text(json.dumps(fixtures(), separators=(',', ':')) + '\n')


def catalog_fixtures(name):
    """Actual catalog activation decisions, reusable across enemy/row-targeted Powers."""
    import importlib
    from spire_rl.game import ChooseEnemyTarget, EnemyDefinition, Stance
    power = importlib.import_module(f'spire_rl.game.content.board_game.powers.{name}').POWER
    cases = []
    enemies = tuple(EnemyDefinition(f'e{i}', 100, 0) for i in range(4))
    def snapshot(state):
        return {'hp': [state.enemy_hp if i == state.active_enemy_index else e.hp for i, e in enumerate(state.enemy_members)],
                'block': [state.enemy_block if i == state.active_enemy_index else e.block for i, e in enumerate(state.enemy_members)],
                'vulnerable': [state.enemy_vulnerable if i == state.active_enemy_index else e.vulnerable for i, e in enumerate(state.enemy_members)],
                'player_hp': state.player_hp, 'weak': state.player_weak, 'energy': state.energy,
                'used': state.power_uses_this_turn.get(power.key, 0), 'rng_state': state.rng.state}
    for stacks, stance, modifiers, block, seed, fallback in product((1, 3), Stance, ((0, 0, 0), (8, 1, 1)), (0, 3), (0, 42), (False, True)):
        state = new_game(deck=(), cards={}, enemies=enemies, enemy_rows=(0, 0, 1, 1), boss_enemy_index=3, player_hp=10)
        state.player_strength, state.player_weak, state.enemy_vulnerable = modifiers
        state.enemy_block, state.energy, state.stance, state.rng = block, 2, stance, RNG(seed)
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=power))
        with patch('spire_rl.game.engine._resolve_end_turn_events'):
            waiting = step(state, EndTurn() if fallback else UsePower(power.key))
            targets = [a.enemy_index for a in legal_actions(waiting) if isinstance(a, ChooseEnemyTarget)]
            choices = [{'target': target, 'after': snapshot(step(waiting, ChooseEnemyTarget(target)))} for target in targets]
        cases.append({'stacks': stacks, 'stance': stance.name.lower(), 'strength': modifiers[0], 'weak': modifiers[1],
                      'vulnerable': modifiers[2], 'block': block, 'seed': seed, 'fallback': fallback,
                      'waiting': snapshot(waiting), 'targets': targets, 'choices': choices})
    return {'schema_version': 1, 'reference': f'actual powers.{name}; step/UsePower/EndTurn/ChooseEnemyTarget; end-turn continuation mocked after activation',
            'cases': cases}
