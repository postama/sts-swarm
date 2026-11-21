"""Actual Distraction callbacks isolate enemy-token events from player debuffs and capped attempts."""
import itertools
import json
from pathlib import Path
from spire_rl.game import Effect, EffectType, Target, new_game
from spire_rl.game.content.board_game.powers.distraction import POWER
from spire_rl.game.engine import _resolve
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    attempts = ((EffectType.APPLY_WEAK, Target.PLAYER), (EffectType.APPLY_WEAK, Target.ENEMY),
        (EffectType.APPLY_WEAK, Target.ENEMY), (EffectType.APPLY_VULNERABLE, Target.ENEMY), (EffectType.APPLY_POISON, Target.ENEMY))
    for block, capped, seed in itertools.product((0, 19, 20), (False, True), (0, 42)):
        state = new_game(deck=(), cards={}, enemy_hp=100, enemy_attack=0)
        state.block, state.rng = block, RNG(seed)
        if capped:
            _resolve(state, Effect(EffectType.APPLY_WEAK, 3, Target.ENEMY))
            _resolve(state, Effect(EffectType.APPLY_VULNERABLE, 3, Target.ENEMY))
            _resolve(state, Effect(EffectType.APPLY_POISON, 30, Target.ENEMY))
        _resolve(state, Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=POWER))
        checkpoints = []
        for op, target in attempts:
            _resolve(state, Effect(op, 1, target))
            checkpoints.append({"python_block": state.block, "block": min(20, state.block),
                "player_weak": state.player_weak, "weak": state.enemy_weak,
                "vulnerable": state.enemy_vulnerable, "poison": state.enemy_poison,
                "rng_state": state.rng.state})
        cases.append({"block": block, "capped": capped, "seed": seed, "checkpoints": checkpoints})
    return {"schema_version": 1, "reference": "actual Distraction POWER and positive token-application callbacks",
        "classification": "python_callback_parity_with_official_block_cap_expectations", "cases": cases}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/enemy_debuff_trigger.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
