"""Actual Blur plays following real manual discard actions, retaining cap corrections."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.blur import CARD, UPGRADED
from spire_rl.game.engine import _discard_chosen_hand


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for count, block, energy in product((0, 1, 2), (0, 18, 19, 20), (0, 1)):
            discarded = [f"discard-{i}" for i in range(count)]
            cards = {key: CardDefinition(key, 0, ()) for key in discarded}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
            state.hand, state.energy, state.block = discarded + [card.key], energy, block
            if count:
                _discard_chosen_hand(state, tuple(range(count)))
            playable = PlayCard(0) in legal_actions(state)
            after = step(state, PlayCard(0)) if playable else state
            cases.append({"key": card.key, "discarded": discarded, "block": block, "energy": energy,
                          "played": playable, "after": {"hand": after.hand, "discard": after.discard_pile,
                          "python_block": after.block, "block": min(20, after.block), "energy": after.energy,
                          "manual_discards": after.cards_discarded_this_turn}})
    return {"schema_version": 1, "reference": "cards.blur; manual discard, legal_actions and step/PlayCard",
            "correction": "official player Block cap 20", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/blur.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
