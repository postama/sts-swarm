"""Parameterized actual-card end-turn fixtures at the pre-enemy cleanup boundary.

Use --cards to share this harness across held card mechanics. No enemy, run or
next-turn behavior is asserted by this boundary fixture.
"""
import argparse
import importlib
import itertools
import json
from pathlib import Path
from unittest.mock import patch

from spire_rl.game import CardDefinition, PlayCard, legal_actions, new_game, step
from spire_rl.game.engine import _resolve_end_turn_events


def snapshot(state):
    return {"hp": state.player_hp, "block": state.block, "weak": state.player_weak,
            "energy": state.energy, "hand": state.hand, "discard": state.discard_pile,
            "exhaust": state.exhaust_pile,
            "retained": sorted(state.hand[i] for i in state.retained_hand_indices),
            "rng_state": state.rng.state}


def fixtures(names):
    cases = []
    for name in names:
        module = importlib.import_module(f"spire_rl.game.content.board_game.cards.{name}")
        for card in (module.CARD,) + ((module.UPGRADED,) if hasattr(module, "UPGRADED") else ()):
            for hp, block, weak, extra in itertools.product((1, 10), (0, 1, 4), (0, 2, 3), (0, 1, 2, 4)):
                idle = [f"idle{i}" for i in range(extra)]
                cards = {key: CardDefinition(key, 0, ()) for key in idle}
                cards[card.key] = card
                state = new_game(deck=(), cards=cards, enemy_hp=40, enemy_attack=0, player_hp=10)
                state.player_hp, state.block, state.player_weak = hp, block, weak
                state.hand, state.energy = [card.key] + idle, 1
                playable = PlayCard(0) in legal_actions(state)
                played = snapshot(step(state, PlayCard(0))) if playable else None
                before = snapshot(state)
                with patch("spire_rl.game.engine._finish_end_turn_enemy_phase"):
                    _resolve_end_turn_events(state, ())
                cases.append({"key": card.key, "source_module": name, "before": before,
                              "playable": playable, "played": played, "after": snapshot(state)})
    return {"schema_version": 1, "classification": "python_catalog_parity",
            "reference": "actual Python cards; legal_actions/PlayCard and _resolve_end_turn_events; enemy phase mocked",
            "cases": cases}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cards", nargs="+", required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    args.output.write_text(json.dumps(fixtures(args.cards), separators=(",", ":")) + "\n")
