"""Empty Body uses the shared Block-before-stance legal-play matrix."""
import json
from pathlib import Path

from spire_rl.game.content.board_game.cards.empty_body import CARD, UPGRADED
from .port_vigilance_fixtures import fixtures as block_stance_fixtures


def fixtures():
    return block_stance_fixtures((CARD, UPGRADED), "cards.empty_body", (0, 1, 2, 6))


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/empty_body.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
