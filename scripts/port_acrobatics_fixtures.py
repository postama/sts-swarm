"""Acrobatics reference plays using the shared draw/discard replay harness."""
import json
from pathlib import Path
from scripts.port_prepared_fixtures import fixtures
from spire_rl.game.content.board_game.cards.acrobatics import CARD, UPGRADED


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/acrobatics.json"
    destination.write_text(json.dumps(fixtures((CARD, UPGRADED), "cards.acrobatics"), indent=2) + "\n")
