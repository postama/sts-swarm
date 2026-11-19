"""Completed card-play and manual-discard counters through actual Python paths."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, CardKind, PlayCard, new_game, step
from spire_rl.game.engine import _discard_chosen_hand


def fixtures():
    cases = []
    for attacks, skills, discards in product((0, 1, 2), (0, 1), (0, 1, 2)):
        plays = [(f"attack-{i}", "attack") for i in range(attacks)] + [(f"skill-{i}", "skill") for i in range(skills)]
        cards = {key: CardDefinition(key, 0, (), card_kind=CardKind[kind.upper()]) for key, kind in plays}
        cards.update({key: CardDefinition(key, 0, ()) for key in ("idle-a", "idle-b")})
        state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
        state.hand = [key for key, _ in plays] + ["idle-a", "idle-b"]
        for _ in plays:
            state = step(state, PlayCard(0))
        if discards:
            _discard_chosen_hand(state, tuple(range(discards)))
        cases.append({"plays": plays, "discards": discards,
                      "cards_played": state.cards_played_this_turn,
                      "attacks_played": state.attacks_played_this_turn,
                      "manual_discards": state.cards_discarded_this_turn})
    return {"schema_version": 1, "classification": "python_parity",
            "reference": "step/PlayCard and _discard_chosen_hand", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/turn_stats.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
