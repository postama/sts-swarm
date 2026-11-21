"""Actual Accuracy applications followed by token and non-token Attack actions."""
import itertools
import json
from pathlib import Path
from spire_rl.game import CardDefinition, CardKind, Effect, EffectType, PlayCard, Stance, Target, new_game, step
from spire_rl.game.actions import UseShiv
from spire_rl.game.content.board_game.powers.accuracy import POWER
from spire_rl.game.engine import _resolve
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    card = CardDefinition("ordinary", 0, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),), card_kind=CardKind.ATTACK)
    for stacks, stance, weak, vulnerable, block, seed in itertools.product((0, 1, 3), Stance, (0, 1), (0, 1), (0, 3), (0, 42)):
        state = new_game(deck=(), cards={"ordinary": card}, enemy_hp=100, enemy_attack=0)
        state.hand, state.shivs, state.stance, state.rng = ["ordinary"], 2, stance, RNG(seed)
        state.energy = 0
        state.player_strength, state.player_weak, state.enemy_vulnerable, state.enemy_block = 2, weak, vulnerable, block
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=POWER))
        snapshots = []
        for action in (UseShiv(0), PlayCard(0), UseShiv(0)):
            state = step(state, action)
            snapshots.append({"hp": state.enemy_hp, "block": state.enemy_block,
                "weak": state.player_weak, "vulnerable": state.enemy_vulnerable,
                "bonus": state.shiv_damage_bonus, "shivs": state.shivs,
                "cards": state.cards_played_this_turn, "attacks": state.attacks_played_this_turn,
                "energy": state.energy, "hand": state.hand, "discard": state.discard_pile,
                "rng_state": state.rng.state})
        cases.append({"stacks": stacks, "stance": stance.name.lower(), "weak": weak,
            "vulnerable": vulnerable, "block": block, "seed": seed, "steps": snapshots})
    return {"schema_version": 1, "classification": "python_accuracy_and_attack_scope_parity",
        "reference": "actual Accuracy POWER; APPLY_POWER, UseShiv and ordinary PlayCard",
        "cases": cases}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/shiv_bonuses.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
