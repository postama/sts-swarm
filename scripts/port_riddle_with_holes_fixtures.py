"""Actual Riddle with Holes plays through the shared Shiv-gain card harness."""
import json
from pathlib import Path
from spire_rl.game.content.board_game.cards.riddle_with_holes import CARD, UPGRADED
from .port_blade_dance_fixtures import fixtures as gain_card_fixtures


def fixtures():
    document = gain_card_fixtures((CARD, UPGRADED))
    document["reference"] = "actual Riddle with Holes CARD/UPGRADED, PlayCard, UseShiv and DiscardExcessShiv"
    return document


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/riddle_with_holes.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
