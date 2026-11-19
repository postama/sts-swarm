"""Actual Battle Trance printed draws, restriction and subsequent blocked draw attempts."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.cards.battle_trance import CARD, UPGRADED
from spire_rl.game.engine import _resolve
from spire_rl.game.rng import RNG


def observed(state):
    return {"hand": list(state.hand), "draw": list(state.draw_pile), "discard": list(state.discard_pile),
            "energy": state.energy, "blocked": state.no_draw, "rng_state": state.rng.state}


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for draw_count, discard_count, blocked, seed in product((0, 2, 6), (0, 2), (False, True), (0, 42)):
            draw = [f"draw-{i}" for i in range(draw_count)]
            discard = [f"discard-{i}" for i in range(discard_count)]
            cards = {key: CardDefinition(key, 0, ()) for key in draw + discard + ["held"]}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
            state.hand, state.draw_pile, state.discard_pile = [card.key, "held"], draw, discard
            state.energy, state.no_draw, state.rng = 0, blocked, RNG(seed)
            after = step(state, PlayCard(0))
            primary = observed(after)
            _resolve(after, Effect(EffectType.DRAW_CARDS, 2, Target.SELF))
            cases.append({"key": card.key, "draw": draw, "discard": discard, "blocked": blocked,
                          "seed": seed, "after": primary, "later_attempt": observed(after)})
    return {"schema_version": 1, "reference": "cards.battle_trance; PlayCard then actual shared draw resolver", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/battle_trance.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
