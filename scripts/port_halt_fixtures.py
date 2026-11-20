"""Halt's ordered grants use the shared public Block/stance replay matrix."""
import json
from pathlib import Path
from spire_rl.game.content.board_game.cards.halt import CARD, UPGRADED
from .port_vigilance_fixtures import fixtures as block_stance_fixtures


def fixtures():
    return block_stance_fixtures((CARD, UPGRADED), "cards.halt", (0, 1, 6))


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/halt.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
