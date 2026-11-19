"""Survivor choices, retaining raw Python cleanup order alongside rule corrections."""
import json
from pathlib import Path
from spire_rl.game import CardDefinition, DiscardCard, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.survivor import CARD, UPGRADED


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for count in (0, 1, 3):
            for block in (0, 19):
                hand = [str(i) for i in range(count)]
                cards = {key: CardDefinition(key, 0, ()) for key in hand}
                cards[card.key] = card
                state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
                state.hand, state.energy, state.block = [card.key] + hand, 3, block
                played = step(state, PlayCard(0))
                actions = [a for a in legal_actions(played) if isinstance(a, DiscardCard)]
                results = []
                for action in actions or [None]:
                    after = step(played, action) if action else played
                    selected = [played.hand[action.hand_index]] if action else []
                    results.append({"selected": selected, "hand": after.hand,
                                    "python_discard": after.discard_pile,
                                    "discard": selected + [card.key], "energy": after.energy,
                                    "python_block": after.block, "block": min(20, after.block)})
                cases.append({"key": card.key, "hand": hand, "block": block, "results": results})
    return {"schema_version": 1, "reference": "cards.survivor; step/PlayCard, legal_actions/DiscardCard",
            "corrections": ["printed discard before played-card cleanup", "player Block cap 20"], "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/survivor.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
