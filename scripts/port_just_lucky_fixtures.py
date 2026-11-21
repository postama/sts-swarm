"""Actual Just Lucky plays across die branches, Scry choices and hit modifiers."""
import itertools
import json
from pathlib import Path

from spire_rl.game import CardDefinition, ChooseScryDiscards, PlayCard, Stance, new_game, step, legal_actions
from spire_rl.game.content.board_game.cards.just_lucky import CARD, UPGRADED
from spire_rl.game.rng import RNG


def snapshot(state):
    return {"hand": state.hand, "draw": state.draw_pile, "discard": state.discard_pile,
            "revealed": state.pending_scry_cards, "energy": state.energy,
            "hp": state.enemy_hp, "enemy_block": state.enemy_block, "weak": state.player_weak,
            "vulnerable": state.enemy_vulnerable, "python_block": state.block,
            "block": min(20, state.block), "rng_state": state.rng.state}


def fixtures():
    cases = []
    branches = ((card, face, size, block, seed, Stance.NEUTRAL, (0, 0, 0), 0)
                for card, face, size, block, seed in itertools.product(
                    (CARD, UPGRADED), range(7), (0, 1, 3), (0, 20), (0, 42)))
    hits = ((card, face, 3, 0, seed, stance, mods, enemy_block)
            for card, face, stance, mods, enemy_block, seed in itertools.product(
                (CARD, UPGRADED), (3, 4), Stance,
                ((0, 0, 0), (8, 0, 1), (2, 1, 1), (0, 1, 0)), (0, 3), (0, 42)))
    for card, face, size, block, seed, stance, mods, enemy_block in (*branches, *hits):
        draw = [f"d{i}" for i in range(size)]
        cards = {key: CardDefinition(key, 0, ()) for key in draw + ["held", "old"]}
        cards[card.key] = card
        state = new_game(deck=(), cards=cards, player_hp=10, enemy_hp=100, enemy_attack=0)
        state.hand, state.draw_pile, state.discard_pile = [card.key, "held"], draw, ["old"]
        state.energy, state.block, state.enemy_roll, state.stance = 0, block, face, stance
        state.player_strength, state.player_weak, state.enemy_vulnerable = mods
        state.enemy_block, state.rng = enemy_block, RNG(seed)
        assert PlayCard(0) in legal_actions(state)
        after = step(state, PlayCard(0))
        actions = [a for a in legal_actions(after) if isinstance(a, ChooseScryDiscards)]
        results = [{"selected": [after.pending_scry_cards[i] for i in a.revealed_indices],
                    "after": snapshot(step(after, a))} for a in actions]
        cases.append({"key": card.key, "face": face, "draw": draw, "block": block,
                      "seed": seed, "stance": stance.name.lower(), "strength": mods[0],
                      "weak": mods[1], "vulnerable": mods[2], "enemy_block": enemy_block,
                      "waiting": snapshot(after), "results": results})
    terminal_examples = []
    for card, face in itertools.product((CARD, UPGRADED), (3, 4)):
        state = new_game(deck=(), cards={card.key: card, "hidden": CardDefinition("hidden", 0, ())},
                         player_hp=10, enemy_hp=1, enemy_attack=0)
        state.hand, state.draw_pile, state.energy, state.enemy_roll = [card.key], ["hidden"], 0, face
        terminal_examples.append({"key": card.key, "face": face, "python": snapshot(step(state, PlayCard(0)))})
    return {"schema_version": 1, "reference": "cards.just_lucky; actual PlayCard and ChooseScryDiscards",
            "classification": "python_catalog_parity_with_official_block_cap_and_victory_corrections",
            "cases": cases, "terminal_examples": terminal_examples}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/just_lucky.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
