"""Inner Peace's conditional draw/stance branch uses the stance-and-draw replay matrix."""
import json
from pathlib import Path

from spire_rl.game.content.board_game.cards.inner_peace import CARD, UPGRADED
from .port_empty_mind_fixtures import fixtures as stance_draw_fixtures


def fixtures():
    return stance_draw_fixtures((CARD, UPGRADED), "cards.inner_peace", ("a", "b", "c", "d"))


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/inner_peace.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
