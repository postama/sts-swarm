"""Tantrum hit-before-Wrath plays and the actual rebound draw pile."""
import json
from pathlib import Path
from spire_rl.game.content.board_game.cards.tantrum import CARD, UPGRADED
from .port_eruption_fixtures import fixtures as hit_stance_fixtures


def fixtures():
    return hit_stance_fixtures((CARD, UPGRADED), "cards.tantrum", include_draw=True)


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/tantrum.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
