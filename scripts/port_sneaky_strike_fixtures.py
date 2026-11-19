"""Sneaky Strike after actual manual discards; refund never grants up-front affordability."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.sneaky_strike import CARD, UPGRADED
from spire_rl.game.engine import _discard_chosen_hand


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for discards, energy in product((0, 1, 2), (1, 2, 5, 6)):
            keys = [f"discard-{i}" for i in range(discards)]
            cards = {key: CardDefinition(key, 0, ()) for key in keys}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, enemy_hp=40, enemy_attack=0)
            state.hand, state.energy = keys + [card.key], energy
            if keys:
                _discard_chosen_hand(state, tuple(range(discards)))
            state.player_strength, state.player_weak = 1, 1
            state.enemy_vulnerable, state.enemy_block = 1, 1
            playable = PlayCard(0) in legal_actions(state)
            after = step(state, PlayCard(0)) if playable else state
            cases.append({"key": card.key, "discards": discards, "energy": energy, "played": playable,
                          "after_energy": after.energy, "hp": after.enemy_hp, "block": after.enemy_block,
                          "weak": after.player_weak, "vulnerable": after.enemy_vulnerable,
                          "hand": after.hand, "discard": after.discard_pile})
    return {"schema_version": 1, "classification": "python_catalog_parity",
            "reference": "cards.sneaky_strike; _discard_chosen_hand and step/PlayCard", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/sneaky_strike.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
