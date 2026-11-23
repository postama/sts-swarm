"""Python per-use Shiv damage bonus, combined with Accuracy and hit modifiers."""
import argparse
import importlib
import itertools
import json
from pathlib import Path
from spire_rl.game import Effect, EffectType, PlayCard, Stance, Target, new_game, step
from spire_rl.game.content.board_game.cards.shiv_surrogate import CARD
from spire_rl.game.content.board_game.powers.accuracy import POWER
from spire_rl.game.engine import _resolve, _use_shiv


def fixtures(copy_cards=None):
    cases = []
    parents = [None]
    if copy_cards:
        parents = []
        for name in copy_cards:
            module = importlib.import_module(f"spire_rl.game.content.board_game.cards.{name}")
            parents.extend((module.CARD, module.UPGRADED))
    for parent, bonus, accuracy, weak, vulnerable, block, stance in itertools.product(parents, (0, 1, 2), (0, 2), (0, 1), (0, 1), (0, 3), (Stance.NEUTRAL, Stance.WRATH)):
        state = new_game(deck=(), cards={parent.key: parent} if parent else {}, enemy_hp=100, enemy_attack=0)
        state.energy, state.shivs, state.player_strength = 0, 1, 2
        state.hand = [parent.key] if parent else []
        state.player_weak, state.enemy_vulnerable, state.enemy_block, state.stance = weak, vulnerable, block, stance
        _resolve(state, Effect(EffectType.APPLY_POWER, accuracy, Target.SELF, power=POWER))
        _use_shiv(state, CARD, bonus_damage=bonus)
        history = state.played_cards_this_turn[-1]
        history_damage = history.effects[0].amount
        if parent:
            state = step(state, PlayCard(0, x_energy=0))
        cases.append({"parent": parent.key if parent else None, "history_damage": history_damage, "bonus": bonus, "accuracy": accuracy, "weak": weak,
            "vulnerable": vulnerable, "block": block, "stance": stance.name.lower(),
            "after": {"hp": state.enemy_hp, "block": state.enemy_block, "weak": state.player_weak,
                "vulnerable": state.enemy_vulnerable, "shivs": state.shivs,
                "cards": state.cards_played_this_turn, "attacks": state.attacks_played_this_turn,
                "energy": state.energy, "rng_state": state.rng.state}})
    return {"schema_version": 1, "reference": "actual Shiv CARD, Accuracy POWER and _use_shiv bonus_damage; optional actual history-copy parent PlayCard; boosted-history damage retained as Python convention pending written clarification",
        "classification": "python_bonus_hit_resource_parity", "cases": cases}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--history-copy-cards", nargs="+")
    parser.add_argument("--output", type=Path, default=Path(__file__).resolve().parents[1] / "elixir/test/fixtures/shiv_use_bonus.json")
    args = parser.parse_args()
    args.output.write_text(json.dumps(fixtures(args.history_copy_cards), separators=(",", ":")) + "\n")
