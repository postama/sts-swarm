"""Python per-use Shiv damage bonus, combined with Accuracy and hit modifiers."""
import itertools
import json
from pathlib import Path
from spire_rl.game import Effect, EffectType, Stance, Target, new_game
from spire_rl.game.content.board_game.cards.shiv_surrogate import CARD
from spire_rl.game.content.board_game.powers.accuracy import POWER
from spire_rl.game.engine import _resolve, _use_shiv


def fixtures():
    cases = []
    for bonus, accuracy, weak, vulnerable, block, stance in itertools.product((0, 1, 2), (0, 2), (0, 1), (0, 1), (0, 3), (Stance.NEUTRAL, Stance.WRATH)):
        state = new_game(deck=(), cards={}, enemy_hp=100, enemy_attack=0)
        state.energy, state.shivs, state.player_strength = 0, 1, 2
        state.player_weak, state.enemy_vulnerable, state.enemy_block, state.stance = weak, vulnerable, block, stance
        _resolve(state, Effect(EffectType.APPLY_POWER, accuracy, Target.SELF, power=POWER))
        _use_shiv(state, CARD, bonus_damage=bonus)
        cases.append({"bonus": bonus, "accuracy": accuracy, "weak": weak,
            "vulnerable": vulnerable, "block": block, "stance": stance.name.lower(),
            "after": {"hp": state.enemy_hp, "block": state.enemy_block, "weak": state.player_weak,
                "vulnerable": state.enemy_vulnerable, "shivs": state.shivs,
                "cards": state.cards_played_this_turn, "attacks": state.attacks_played_this_turn,
                "energy": state.energy, "rng_state": state.rng.state}})
    return {"schema_version": 1, "reference": "actual Shiv CARD, Accuracy POWER; _use_shiv bonus_damage",
        "classification": "python_bonus_hit_resource_parity", "cases": cases}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/shiv_use_bonus.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
