"""Prepared actual draw/discard choices with raw Python cleanup order preserved."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, DiscardCard, DiscardCards, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.prepared import CARD, UPGRADED
from spire_rl.game.rng import RNG


def fixtures(variants=(CARD, UPGRADED), reference="cards.prepared"):
    cases = []
    for card in variants:
        for old_count, draw_count, blocked, seed in product((0, 1, 2), (0, 1, 3), (False, True), (0, 42)):
            hand = [f"old-{i}" for i in range(old_count)]
            draw = [f"draw-{i}" for i in range(draw_count)]
            discard = ["discard-a", "discard-b"]
            cards = {key: CardDefinition(key, 0, ()) for key in hand + draw + discard}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
            state.hand, state.draw_pile, state.discard_pile = [card.key] + hand, list(draw), list(discard)
            state.energy, state.no_draw, state.rng = 1, blocked, RNG(seed)
            state.retained_hand_indices = set(range(1, old_count + 1))
            played = step(state, PlayCard(0))
            actions = [a for a in legal_actions(played) if isinstance(a, (DiscardCard, DiscardCards))]
            results = []
            for action in actions or [None]:
                indices = ((action.hand_index,) if isinstance(action, DiscardCard) else action.hand_indices) if action else ()
                selected = [played.hand[i] for i in indices]
                after = step(played, action) if action else played
                corrected = list(after.discard_pile)
                corrected.remove(card.key)
                corrected.append(card.key)
                results.append({"selected": selected, "hand": after.hand, "draw": after.draw_pile,
                                "python_discard": after.discard_pile, "discard": corrected,
                                "energy": after.energy, "rng_state": after.rng.state,
                                "manual_discards": after.cards_discarded_this_turn,
                                "retained": sorted(after.hand[i] for i in after.retained_hand_indices)})
            cases.append({"key": card.key, "before_hand": hand, "before_draw": draw, "before_discard": discard,
                          "blocked": blocked, "seed": seed, "results": results})
    return {"schema_version": 1, "reference": reference + "; PlayCard/DiscardCard/DiscardCards",
            "correction": "printed discard before played-card cleanup", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/prepared.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
