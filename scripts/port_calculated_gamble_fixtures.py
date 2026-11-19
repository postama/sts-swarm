"""Actual whole-hand discard/draw plays, with the After Image discrepancy retained."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards.calculated_gamble import CARD, UPGRADED
from spire_rl.game.content.board_game.cards.after_image import CARD as AFTER_IMAGE
from spire_rl.game.rng import RNG


def observed(state):
    return {"hand": state.hand, "draw": state.draw_pile, "discard": state.discard_pile,
            "exhaust": state.exhaust_pile, "energy": state.energy, "block": state.block,
            "rng_state": state.rng.state, "manual_discards": state.cards_discarded_this_turn,
            "retained": sorted(state.hand[i] for i in state.retained_hand_indices)}


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for hand_count, draw_count, discard_count, blocked, seed in product(
            (0, 1, 4), (0, 2), (0, 2), (False, True), (0, 42)
        ):
            hand = [f"held-{i}" for i in range(hand_count)]
            draw = [f"draw-{i}" for i in range(draw_count)]
            discard = [f"discard-{i}" for i in range(discard_count)]
            cards = {key: CardDefinition(key, 0, ()) for key in hand + draw + discard}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
            state.hand, state.draw_pile, state.discard_pile = [card.key] + hand, draw, discard
            state.energy, state.no_draw, state.rng = 1, blocked, RNG(seed)
            state.retained_hand_indices = set(range(1, len(state.hand)))
            after = step(state, PlayCard(0))
            cases.append({"key": card.key, "hand": hand, "draw": draw, "discard": discard,
                          "blocked": blocked, "seed": seed, "after": observed(after)})
    state = new_game(deck=(), cards={CARD.key: CARD, AFTER_IMAGE.key: AFTER_IMAGE,
                    "held": CardDefinition("held", 0, ()), "draw": CardDefinition("draw", 0, ())},
                    enemy_hp=20, enemy_attack=0)
    state.hand, state.draw_pile, state.energy = [AFTER_IMAGE.key, CARD.key, "held"], ["draw"], 1
    state = step(state, PlayCard(0))
    state = step(state, PlayCard(0))
    return {"schema_version": 1, "reference": "cards.calculated_gamble; PlayCard",
            "cases": cases, "after_image_python": observed(state),
            "discrepancy": "DISCARD_HAND_AND_DRAW calls _on_manual_discard but omits DISCARD_ACTION"}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/calculated_gamble.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
