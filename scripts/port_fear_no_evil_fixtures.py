"""Fear No Evil uses shared hit/stance replays, with a lethal starting-Wrath case."""
import json
from pathlib import Path

from spire_rl.game import Stance
from spire_rl.game.content.board_game.cards.fear_no_evil import CARD, UPGRADED
from .port_eruption_fixtures import fixtures as hit_stance_fixtures


def fixtures():
    return hit_stance_fixtures((CARD, UPGRADED), "cards.fear_no_evil", Stance.WRATH)


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/fear_no_evil.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
