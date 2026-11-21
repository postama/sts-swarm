"""Actual Cloak and Dagger plays with raw timing and capped-Block expectations."""
import itertools
import json
from pathlib import Path
from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, new_game, step
from spire_rl.game.actions import DiscardExcessShiv, UseShiv
from spire_rl.game.content.board_game.cards.cloak_and_dagger import CARD, UPGRADED
from spire_rl.game.content.board_game.powers.accuracy import POWER
from spire_rl.game.engine import _resolve
from spire_rl.game.rng import RNG


def snapshot(state):
    return {"stored": min(5, state.shivs), "excess": max(0, state.shivs - 5),
            "hp": state.enemy_hp, "block": state.enemy_block,
            "player_block": min(20, state.block), "python_player_block": state.block,
            "weak": state.player_weak, "vulnerable": state.enemy_vulnerable,
            "energy": state.energy, "cards": state.cards_played_this_turn,
            "attacks": state.attacks_played_this_turn, "hand": state.hand,
            "discard": state.discard_pile, "rng_state": state.rng.state}


def fixtures():
    cases = []
    for card, initial, policy, accuracy, block, seed in itertools.product((CARD, UPGRADED), (0, 4, 5), ("use", "skip"), (0, 2), (0, 20), (0, 42)):
        cards = {card.key: card, "idle": CardDefinition("idle", 0, ())}
        state = new_game(deck=(), cards=cards, enemy_hp=100, enemy_attack=0)
        state.hand, state.shivs, state.rng, state.block = [card.key, "idle"], initial, RNG(seed), block
        state.player_strength, state.player_weak, state.enemy_vulnerable, state.enemy_block = 2, 1, 1, 3
        _resolve(state, Effect(EffectType.APPLY_POWER, accuracy, Target.SELF, power=POWER))
        state = step(state, PlayCard(0))
        after_play = snapshot(state)
        decisions = []
        while state.shivs > 5:
            state = step(state, UseShiv(0) if policy == "use" else DiscardExcessShiv())
            decisions.append(policy)
        settled = snapshot(state)
        state = step(state, UseShiv(0))
        cases.append({"key": card.key, "initial": initial, "policy": policy,
            "accuracy": accuracy, "block": block, "seed": seed, "after_play": after_play,
            "decisions": decisions, "settled": settled, "after_use": snapshot(state)})
    return {"schema_version": 1, "reference": "actual Cloak and Dagger CARD/UPGRADED, PlayCard and Shiv actions",
        "classification": "normalized_python_parity_after_overflow_with_immediate_continuation_and_block_cap_corrections", "cases": cases}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/cloak_and_dagger.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
