"""Run the actual Time Warp definition through the shared countdown reference harness."""
import json
from pathlib import Path
from scripts.port_play_budget_fixtures import fixtures
from spire_rl.game.content.board_game.powers.time_warp import POWER

if __name__ == "__main__":
    document = fixtures(POWER)
    document["reference"] = "powers.time_warp.POWER; actual APPLY_POWER, legal_actions and PlayCard"
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/time_warp.json"
    path.write_text(json.dumps(document, indent=2) + "\n")
