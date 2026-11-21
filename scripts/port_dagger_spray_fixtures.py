"""Actual Dagger Spray choices through the shared row-hit fixture harness."""
import json
from pathlib import Path
from spire_rl.game.content.board_game.cards.dagger_spray import CARD, UPGRADED
from .port_conclude_fixtures import fixtures as row_hit_fixtures


def fixtures():
    document = row_hit_fixtures((CARD, UPGRADED))
    document["reference"] = "actual Dagger Spray CARD/UPGRADED; legal_actions, PlayCard and ChooseEnemyTarget; rows/Boss"
    return document


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/dagger_spray.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
