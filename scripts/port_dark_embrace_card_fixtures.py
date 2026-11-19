"""Dark Embrace card-play-to-stacked-Power comparisons."""
import json
from pathlib import Path
from spire_rl.game import CardDefinition, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards.dark_embrace import CARD, UPGRADED
from spire_rl.game.engine import _exhaust_card, _pop_hand


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for copies in (1, 2):
            draw = ["a", "b", "c"]
            cards = {key: CardDefinition(key, 0, ()) for key in ["source"] + draw}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
            state.energy = 6
            state.hand = [card.key] * copies + ["source"]
            state.draw_pile = list(draw)
            for _ in range(copies):
                state = step(state, PlayCard(0))
            _exhaust_card(state, _pop_hand(state, 0))
            cases.append({"key": card.key, "copies": copies, "draw": draw,
                          "after_energy": state.energy, "after_hand": state.hand,
                          "after_draw": state.draw_pile,
                          "active_power_count": len(state.active_powers),
                          "stacks": state.power_stacks["BGDark Embrace"]})
    return {"schema_version": 1, "classification": "python_catalog_parity",
            "reference": "cards.dark_embrace; step/PlayCard then _exhaust_card",
            "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/dark_embrace_card.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
