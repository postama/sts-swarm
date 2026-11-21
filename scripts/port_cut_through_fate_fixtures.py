"""Actual Cut Through Fate hit, Scry selections and follow-up draws under controlled RNG."""
import itertools
import json
from pathlib import Path

from spire_rl.game import CardDefinition, ChooseScryDiscards, PlayCard, Stance, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.cut_through_fate import CARD, UPGRADED
from spire_rl.game.rng import RNG


def snapshot(state):
    return {"hand": state.hand, "draw": state.draw_pile, "discard": state.discard_pile,
            "revealed": state.pending_scry_cards, "energy": state.energy,
            "hp": state.enemy_hp, "block": state.enemy_block, "weak": state.player_weak,
            "vulnerable": state.enemy_vulnerable, "rng_state": state.rng.state}


def fixtures():
    cases = []
    pile_cases = ((card, size, blocked, energy, seed, Stance.NEUTRAL, (0, 0, 0), 0)
                  for card, size, blocked, energy, seed in itertools.product(
                      (CARD, UPGRADED), (0, 1, 2, 4), (False, True), (0, 1), (0, 42)))
    hit_cases = ((card, 3, False, 1, seed, stance, modifiers, block)
                 for card, stance, modifiers, block, seed in itertools.product(
                     (CARD, UPGRADED), Stance,
                     ((0, 0, 0), (8, 0, 1), (2, 1, 1), (0, 1, 0)), (0, 3), (0, 42)))
    for card, size, blocked, energy, seed, stance, modifiers, block in (*pile_cases, *hit_cases):
        draw = [f"d{i}" for i in range(size)]
        cards = {key: CardDefinition(key, 0, ()) for key in draw + ["held", "old"]}
        cards[card.key] = card
        state = new_game(deck=(), cards=cards, player_hp=10, enemy_hp=100, enemy_attack=0)
        state.hand, state.draw_pile, state.discard_pile = [card.key, "held"], draw, ["old"]
        state.no_draw, state.energy, state.rng, state.stance = blocked, energy, RNG(seed), stance
        state.player_strength, state.player_weak, state.enemy_vulnerable = modifiers
        state.enemy_block = block
        played = PlayCard(0) in legal_actions(state)
        after = step(state, PlayCard(0)) if played else state
        actions = [a for a in legal_actions(after) if isinstance(a, ChooseScryDiscards)]
        results = [{"selected": [after.pending_scry_cards[i] for i in a.revealed_indices],
                    "after": snapshot(step(after, a))} for a in actions]
        if played and not actions:
            results = [{"selected": [], "after": snapshot(after)}]
        cases.append({"key": card.key, "draw": draw, "block": block, "blocked": blocked,
                      "energy": energy, "seed": seed, "stance": stance.name.lower(),
                      "strength": modifiers[0], "weak": modifiers[1], "vulnerable": modifiers[2],
                      "played": played, "waiting": snapshot(after), "results": results})
    terminal_examples = []
    for card in (CARD, UPGRADED):
        cards = {card.key: card, "hidden": CardDefinition("hidden", 0, ())}
        state = new_game(deck=(), cards=cards, player_hp=10, enemy_hp=1, enemy_attack=0)
        state.hand, state.draw_pile, state.energy, state.rng = [card.key], ["hidden"], 1, RNG(42)
        terminal_examples.append({"key": card.key, "python": snapshot(step(state, PlayCard(0))),
                                  "classification": "official_immediate_victory_correction"})
    return {"schema_version": 1, "reference": "cards.cut_through_fate; actual PlayCard and ChooseScryDiscards",
            "classification": "python_catalog_parity_for_nonterminal_outcomes", "cases": cases,
            "terminal_examples": terminal_examples}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/cut_through_fate.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
