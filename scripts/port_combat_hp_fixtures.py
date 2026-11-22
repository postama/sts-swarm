"""HP-loss history versus Python's combat-lifetime loss flag."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import Effect, EffectType, Target, new_game
from spire_rl.game.engine import _resolve


def fixtures():
    cases = []
    for kind, block, amount in product(("damage", "lose_hp"), (0, 2, 5), (0, 1, 3)):
        state = new_game(deck=(), enemy_hp=20, enemy_attack=0, player_hp=10, player_max_hp=10)
        state.block = block
        effect = Effect(EffectType.DEAL_DAMAGE if kind == "damage" else EffectType.LOSE_HP,
                        amount, Target.PLAYER if kind == "damage" else Target.SELF)
        _resolve(state, effect)
        lost = 10 - state.player_hp
        _resolve(state, Effect(EffectType.HEAL, 3, Target.SELF))
        cases.append({"kind": kind, "block": block, "amount": amount, "lost": lost,
                      "hp": state.player_hp, "after_block": state.block, "lost_flag": state.player_lost_hp_this_combat})
    return {"schema_version": 1, "classification": "python_parity",
            "reference": "engine._resolve; player_lost_hp_this_combat", "cases": cases}


def threshold_defeat_fixtures(*, thresholds=(1, 3, 7, 8), hp_values=(0, 1, 6, 7, 8, 9, 20)):
    """Actual non-damage defeats, retaining raw tokens beside official cleanup."""
    cases = []
    for threshold, hp, block, vulnerable in product(thresholds, hp_values, (0, 5), (0, 2)):
        state = new_game(deck=(), cards={}, enemy_hp=20, enemy_attack=0)
        state.enemy_hp, state.enemy_block, state.enemy_vulnerable = hp, block, vulnerable
        _resolve(state, Effect(EffectType.DEFEAT_ENEMY_IF_HP_AT_MOST, threshold, Target.ENEMY))
        defeated = hp > 0 and state.enemy_hp == 0
        cases.append({"threshold": threshold, "hp": hp, "block": block, "vulnerable": vulnerable,
            "after_hp": state.enemy_hp, "python_block": state.enemy_block,
            "python_vulnerable": state.enemy_vulnerable, "defeated": defeated,
            "after_block": 0 if defeated else block, "after_vulnerable": 0 if defeated else vulnerable})
    return {"schema_version": 1, "reference": "actual engine._resolve DEFEAT_ENEMY_IF_HP_AT_MOST",
            "correction": "official newly defeated enemy token cleanup", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/combat_hp.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")


def budget_fixtures(*, limits=(1, 3), power_definition=None):
    """Shared total-loss budgets across damage, direct loss, healing, reapplication and reset."""
    from unittest.mock import patch
    from spire_rl.game import PowerDefinition, Trigger, TriggeredEffect
    from spire_rl.game.engine import _start_turn
    from spire_rl.game.rng import RNG
    cases = []
    for limit, prior, block, heal, reapply, seed in product(limits, (0, 1, 2), (0, 2), (False, True), (False, True), (0, 42)):
        power = power_definition or PowerDefinition('budget', (Effect(EffectType.SET_HP_LOSS_CAP, limit, Target.SELF),),
            (TriggeredEffect(Trigger.TURN_START, 1.0, (Effect(EffectType.CLEAR_HP_LOSS_CAP, 0, Target.SELF),)),), max_stacks=1)
        state = new_game(deck=(), cards={}, enemy_hp=100, enemy_attack=0, player_hp=10, player_max_hp=10)
        state.block, state.rng = block, RNG(seed)
        operations = [('loss', prior), ('apply', 1), ('damage', 5), ('damage', 2)]
        if heal: operations.append(('heal', 3))
        if reapply: operations.append(('apply', 1))
        operations += [('loss', 1), ('damage', 4), ('reset', 0), ('loss', 2)]
        checkpoints = []
        for op, amount in operations:
            if op == 'reset':
                with patch('spire_rl.game.engine._complete_start_turn'):
                    _start_turn(state)
            else:
                effect_type = {'loss': EffectType.LOSE_HP, 'apply': EffectType.APPLY_POWER, 'damage': EffectType.DEAL_DAMAGE, 'heal': EffectType.HEAL}[op]
                _resolve(state, Effect(effect_type, amount, Target.PLAYER if op == 'damage' else Target.SELF,
                                       power=power if op == 'apply' else None))
            checkpoints.append({'op': op, 'amount': amount, 'hp': state.player_hp, 'block': state.block,
                                'lost_this_turn': state.player_hp_lost_this_turn,
                                'remaining': state.player_hp_loss_cap_remaining,
                                'active': bool(state.power_stacks.get(power.key, 0)), 'rng_state': state.rng.state})
        cases.append({'limit': limit, 'block': block, 'seed': seed, 'checkpoints': checkpoints})
    return {'schema_version': 1, 'reference': 'actual engine._lose_player_hp, SET_HP_LOSS_CAP, healing and _start_turn; draws mocked after reset', 'cases': cases}
