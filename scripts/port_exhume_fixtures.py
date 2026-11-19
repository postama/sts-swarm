"""Actual Exhume plays and eligible recovery actions, including Exhume exclusions."""
import json
from pathlib import Path
from spire_rl.game import CardDefinition, ChooseExhaustCard, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.exhume import CARD, UPGRADED


def fixtures():
    cases = []
    for card, other in ((CARD, UPGRADED), (UPGRADED, CARD)):
        for count in (0, 1, 2):
            for blocked in (False, True):
                for energy in (0, 1):
                    eligible = [f"eligible-{i}" for i in range(count)]
                    exhaust = eligible + ([other.key] if blocked else [])
                    cards = {key: CardDefinition(key, 0, ()) for key in eligible + ["idle-hand"]}
                    cards.update({card.key: card, other.key: other})
                    state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
                    state.hand, state.exhaust_pile, state.energy = [card.key, "idle-hand"], list(exhaust), energy
                    results = []
                    if PlayCard(0) in legal_actions(state):
                        played = step(state, PlayCard(0))
                        choices = [a for a in legal_actions(played) if isinstance(a, ChooseExhaustCard)]
                        for action in choices or [None]:
                            after = step(played, action) if action else played
                            selected = [played.exhaust_pile[action.exhaust_index]] if action else eligible
                            results.append({"selected": selected, "hand": after.hand,
                                            "exhaust": after.exhaust_pile, "energy": after.energy})
                    cases.append({"key": card.key, "before_exhaust": exhaust, "eligible": eligible,
                                  "energy": energy, "results": results})
    return {"schema_version": 1, "classification": "python_catalog_parity",
            "reference": "cards.exhume; step/PlayCard and ChooseExhaustCard", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/exhume.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
