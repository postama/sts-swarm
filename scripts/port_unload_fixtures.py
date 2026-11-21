"""Actual Unload initial hit and every chosen token use, retaining parent timing differences."""
import itertools
import json
from pathlib import Path
from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, new_game, step
from spire_rl.game.actions import ChooseEnemyTarget
from spire_rl.game.content.board_game.cards.unload import CARD, UPGRADED
from spire_rl.game.content.board_game.powers.accuracy import POWER
from spire_rl.game.engine import _resolve
from spire_rl.game.rng import RNG


def snapshot(state):
    return {"hp": state.enemy_hp, "block": state.enemy_block, "weak": state.player_weak,
        "vulnerable": state.enemy_vulnerable, "energy": state.energy, "shivs": state.shivs,
        "cards": state.cards_played_this_turn, "attacks": state.attacks_played_this_turn,
        "pending": len(state.pending_enemy_target_effects), "hand": state.hand,
        "discard": state.discard_pile, "rng_state": state.rng.state}


def fixtures():
    cases = []
    for card, shivs, accuracy, weak, vulnerable, block, seed in itertools.product((CARD, UPGRADED), (0, 1, 3, 5), (0, 2), (0, 2), (0, 2), (0, 3), (0, 42)):
        state = new_game(deck=(), cards={card.key: card, "old": CardDefinition("old", 0, ())}, enemy_hp=100, enemy_attack=0)
        state.hand, state.discard_pile, state.shivs, state.energy, state.rng = [card.key], ["old"], shivs, 1, RNG(seed)
        state.player_strength, state.player_weak, state.enemy_vulnerable, state.enemy_block = 1, weak, vulnerable, block
        _resolve(state, Effect(EffectType.APPLY_POWER, accuracy, Target.SELF, power=POWER))
        state = step(state, PlayCard(0))
        checkpoints = [snapshot(state)]
        while state.pending_enemy_target_effects:
            state = step(state, ChooseEnemyTarget(0))
            checkpoints.append(snapshot(state))
        cases.append({"key": card.key, "shivs": shivs, "accuracy": accuracy, "weak": weak,
            "vulnerable": vulnerable, "block": block, "seed": seed, "checkpoints": checkpoints})
    return {"schema_version": 1, "reference": "actual Unload CARD/UPGRADED; PlayCard and ChooseEnemyTarget",
        "classification": "python_hit_resource_parity_with_parent_count_and_cleanup_timing_distinction", "cases": cases}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/unload.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
