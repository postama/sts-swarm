"""Actual Storm of Steel legal discard subsets, gain and normalized overflow results."""
import itertools
import json
from pathlib import Path
from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, legal_actions, new_game, step
from spire_rl.game.actions import DiscardExcessShiv, UseShiv
from spire_rl.game.content.board_game.cards.storm_of_steel import CARD, UPGRADED
from spire_rl.game.content.board_game.powers.accuracy import POWER
from spire_rl.game.engine import _resolve
from spire_rl.game.rng import RNG


def snapshot(state):
    return {"stored": min(5, state.shivs), "excess": max(0, state.shivs - 5),
        "hp": state.enemy_hp, "block": state.enemy_block, "weak": state.player_weak,
        "vulnerable": state.enemy_vulnerable, "energy": state.energy,
        "cards": state.cards_played_this_turn, "attacks": state.attacks_played_this_turn,
        "manual_discards": state.cards_discarded_this_turn,
        "hand": state.hand, "discard": state.discard_pile,
        "retained": sorted(state.hand[i] for i in state.retained_hand_indices), "rng_state": state.rng.state}


def fixtures():
    cases = []
    for card, count, initial, accuracy, seed in itertools.product((CARD, UPGRADED), (0, 1, 3), (0, 4, 5), (0, 2), (0, 42)):
        hand = [f"held-{i}" for i in range(count)]
        costs = {key: (i + 1) % 3 for i, key in enumerate(hand)}
        cards = {key: CardDefinition(key, cost, ()) for key, cost in costs.items()}
        cards[card.key] = card
        state = new_game(deck=(), cards=cards, enemy_hp=100, enemy_attack=0)
        state.hand, state.shivs, state.rng, state.energy = [card.key] + hand, initial, RNG(seed), 1
        state.retained_hand_indices = set(range(1, len(state.hand)))
        state.player_strength, state.player_weak, state.enemy_vulnerable, state.enemy_block = 2, 1, 1, 3
        _resolve(state, Effect(EffectType.APPLY_POWER, accuracy, Target.SELF, power=POWER))
        actions = [a for a in legal_actions(state) if isinstance(a, PlayCard) and a.hand_index == 0]
        results = []
        for action in actions:
            after = step(state, action)
            after_play = snapshot(after)
            decisions = []
            while after.shivs > 5:
                use = len(decisions) % 2 == 0
                after = step(after, UseShiv(0) if use else DiscardExcessShiv())
                decisions.append("use" if use else "skip")
            results.append({"selected": [hand[i] for i in action.hand_indices],
                "after_play": after_play, "decisions": decisions, "settled": snapshot(after)})
        cases.append({"key": card.key, "hand": hand, "costs": costs,
            "initial": initial, "accuracy": accuracy, "seed": seed, "results": results})
    return {"schema_version": 1, "reference": "actual Storm of Steel CARD/UPGRADED; legal_actions, PlayCard and Shiv actions",
        "classification": "normalized_python_parity_after_overflow_with_immediate_card_cleanup_correction", "cases": cases}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/storm_of_steel.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
