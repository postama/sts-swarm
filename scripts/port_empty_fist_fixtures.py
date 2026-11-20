"""Actual Empty Fist plays using the shared hit-before-stance comparison matrix."""
import json
from pathlib import Path
from spire_rl.game.content.board_game.cards.empty_fist import CARD, UPGRADED
from .port_eruption_fixtures import fixtures as transition_fixtures


def fixtures():
    return transition_fixtures((CARD, UPGRADED), "cards.empty_fist")


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/empty_fist.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
