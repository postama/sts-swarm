"""Warcry draw-then-topdeck choices through Python's actual pending action."""
import json
from itertools import product
from dataclasses import replace
from pathlib import Path
from spire_rl.game import CardDefinition, PlayCard, PutHandCardOnDrawTop, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.warcry import CARD, UPGRADED
from spire_rl.game.content.board_game.cards.dark_embrace import CARD as DARK_EMBRACE
from spire_rl.game.rng import RNG


def fixtures(card_definitions=(CARD, UPGRADED), *, reference="cards.warcry", postdraw_topdeck_text=False):
    original_definitions = card_definitions
    if postdraw_topdeck_text:
        card_definitions = tuple(replace(card, effects=tuple(
            replace(effect, requires_nonempty_hand_before_effects=False)
            if effect.requires_nonempty_hand_before_effects else effect for effect in card.effects))
            for card in card_definitions)
    cases = []
    for card in card_definitions:
        for count, old, blocked, seed in product((0, 1, 4), (False, True), (False, True), (0, 42)):
            draw = [f"draw-{i}" for i in range(count)]
            discard = ["discard-a", "discard-b"]
            hand = ["old"] if old else []
            cards = {key: CardDefinition(key, 0, ()) for key in draw + discard + hand}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
            state.hand, state.draw_pile, state.discard_pile = [card.key] + hand, list(draw), list(discard)
            state.energy, state.no_draw, state.rng = 1, blocked, RNG(seed)
            state.retained_hand_indices = {1} if old else set()
            played = step(state, PlayCard(0))
            actions = [a for a in legal_actions(played) if isinstance(a, PutHandCardOnDrawTop)]
            results = []
            for action in actions or [None]:
                after = step(played, action) if action else played
                results.append({"selected": [played.hand[action.hand_index]] if action else [],
                                "hand": after.hand, "draw": after.draw_pile, "discard": after.discard_pile,
                                "exhaust": after.exhaust_pile, "energy": after.energy, "rng_state": after.rng.state,
                                "retained": sorted(after.hand[i] for i in after.retained_hand_indices)})
            cases.append({"key": card.key, "before_hand": hand, "before_draw": draw, "before_discard": discard,
                          "blocked": blocked, "seed": seed, "results": results})
    cards = {key: CardDefinition(key, 0, ()) for key in ("old", "a", "b", "c")}
    base = card_definitions[0]
    cards.update({base.key: base, DARK_EMBRACE.key: DARK_EMBRACE})
    state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
    state.hand, state.draw_pile, state.energy = [DARK_EMBRACE.key, base.key, "old"], ["a", "b", "c"], 3
    state = step(step(state, PlayCard(0)), PlayCard(0))
    interaction = {"classification": "official_timing_correction",
                   "python_hand_before_topdeck": state.hand, "python_exhaust_before_topdeck": state.exhaust_pile,
                   "python_topdeck_choices": [state.hand[a.hand_index] for a in legal_actions(state)
                                              if isinstance(a, PutHandCardOnDrawTop)]}
    document = {"schema_version": 1, "classification": "python_catalog_parity",
            "reference": reference + "; step/PlayCard and PutHandCardOnDrawTop",
            "cases": cases, "dark_embrace_timing": interaction}
    if postdraw_topdeck_text:
        python = fixtures(original_definitions, reference=reference)
        for corrected, original in zip(cases, python["cases"]):
            corrected["python_results"] = original["results"]
            corrected["classification"] = ("printed_postdraw_topdeck_correction"
                if corrected["results"] != original["results"] else "python_catalog_parity")
        document["classification"] = "printed_postdraw_topdeck_correction_with_python_results_retained"
    return document


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/warcry.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
