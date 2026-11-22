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
