"""Actual Catalyst plays through the shared two-enemy Poison card harness."""
import json
from pathlib import Path
from spire_rl.game.content.board_game.cards.catalyst import CARD, UPGRADED
from .port_deadly_poison_fixtures import fixtures as poison_card_fixtures, snapshot


def catalyst_snapshot(state):
    return snapshot(state) | {"exhaust": state.exhaust_pile}


def fixtures():
    document = poison_card_fixtures((CARD, UPGRADED), (0, 1, 3, 10, 15, 29, 30), (0, 10, 20), catalyst_snapshot)
    document["reference"] = "actual Catalyst CARD/UPGRADED; legal_actions, PlayCard and Poison callback"
    return document


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/catalyst.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
