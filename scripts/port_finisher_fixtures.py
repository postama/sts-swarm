"""Finisher plays after actual earlier Attack plays, including zero-hit status cleanup."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, CardKind, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards.finisher import CARD, UPGRADED


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for prior, strength, weak, vulnerable, block in product((0, 1, 3), (0, 2), (0, 1), (0, 1), (0, 3)):
            earlier = [f"prior-{i}" for i in range(prior)]
            cards = {key: CardDefinition(key, 0, (), card_kind=CardKind.ATTACK) for key in earlier}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, enemy_hp=100, enemy_attack=0)
            state.hand, state.energy = earlier + [card.key], 3
            for _ in earlier:
                state = step(state, PlayCard(0))
            state.player_strength, state.player_weak = strength, weak
            state.enemy_vulnerable, state.enemy_block = vulnerable, block
            after = step(state, PlayCard(0))
            cases.append({"key": card.key, "prior": prior, "strength": strength, "weak": weak,
                          "vulnerable": vulnerable, "block": block,
                          "after_hp": after.enemy_hp, "after_block": after.enemy_block,
                          "after_weak": after.player_weak, "after_vulnerable": after.enemy_vulnerable,
                          "after_energy": after.energy, "attacks": after.attacks_played_this_turn,
                          "cards": after.cards_played_this_turn, "discard": after.discard_pile})
    return {"schema_version": 1, "classification": "python_catalog_parity",
            "reference": "cards.finisher and actual prior step/PlayCard sequences", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/finisher.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
