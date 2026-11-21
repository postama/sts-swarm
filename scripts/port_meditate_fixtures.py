"""Actual Python Meditate plays and all pre-play discard selections, including empty piles."""
import itertools
import json
from pathlib import Path

from spire_rl.game import CardDefinition, CardKind, PlayCard, Stance, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.meditate import CARD, UPGRADED
from spire_rl.game.rng import RNG


def snapshot(state):
    return {"hand": state.hand, "discard": state.discard_pile, "energy": state.energy,
            "stance": state.stance.name.lower(), "changed": state.stance_changed_this_turn,
            "grants": sorted(state.hand[i] for i in state.forced_retain_hand_indices),
            "retained": sorted(state.hand[i] for i in state.retained_hand_indices),
            "conclusion": state.power_stacks.get("BGConclusionPower", 0),
            "legal_plays": sum(isinstance(a, PlayCard) for a in legal_actions(state)),
            "rng_state": state.rng.state}


def fixtures():
    cases = []
    for card, count, stance, energy, seed in itertools.product((CARD, UPGRADED), range(4),
                                                             Stance, (0, 1, 6), (0, 42)):
        discard = [f"d{i}" for i in range(count)]
        cards = {key: CardDefinition(key, 0, (), card_kind=CardKind.SKILL) for key in ["held"] + discard}
        cards[card.key] = card
        state = new_game(deck=(), cards=cards, enemy_hp=40, enemy_attack=0, player_hp=10)
        state.hand, state.discard_pile = [card.key, "held"], discard
        state.energy, state.stance, state.rng = energy, stance, RNG(seed)
        state.retained_hand_indices = {1}
        actions = [a for a in legal_actions(state) if isinstance(a, PlayCard) and a.hand_index == 0]
        results = []
        for action in actions:
            after = step(state, action)
            results.append({"selected": [discard[i] for i in action.discard_indices], "after": snapshot(after)})
        cases.append({"key": card.key, "discard": discard, "stance": stance.name.lower(),
                      "energy": energy, "seed": seed, "results": results})
    return {"schema_version": 1, "classification": "python_catalog_parity",
            "reference": "cards.meditate; actual legal_actions and step/PlayCard with discard_indices",
            "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/meditate.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
