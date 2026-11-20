"""Actual Impatience plays across hand traits, draw restrictions and reshuffles."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, CardKind, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.impatience import CARD, UPGRADED
from spire_rl.game.rng import RNG

HANDS = ((), (CardKind.ATTACK,), (CardKind.SKILL,), (CardKind.POWER,),
         (CardKind.STATUS,), (CardKind.CURSE,), (CardKind.ATTACK, CardKind.SKILL),
         (CardKind.ATTACK, CardKind.ATTACK))
PILES = ((["draw-a", "draw-b", "draw-c"], []),
         (["draw-a"], ["discard-a", "discard-attack"]),
         ([], ["discard-a", "discard-attack"]), ([], []))


def fixtures():
    cases = []
    for card, kinds, blocked, seed, (draw, discard) in product(
            (CARD, UPGRADED), HANDS, (False, True), (0, 42), PILES):
        held = [{"copy": f"held-{i}", "kind": kind.name.lower()} for i, kind in enumerate(kinds)]
        cards = {entry["copy"]: CardDefinition(entry["copy"], 0, (), card_kind=kind,
                 power=kind == CardKind.POWER) for entry, kind in zip(held, kinds)}
        cards.update({copy: CardDefinition(copy, 0, (), card_kind=CardKind.ATTACK
                      if copy == "discard-attack" else CardKind.SKILL) for copy in draw + discard})
        cards[card.key] = card
        state = new_game(deck=(), cards=cards, enemy_hp=40, enemy_attack=0)
        state.hand = [card.key] + [entry["copy"] for entry in held]
        state.draw_pile, state.discard_pile = list(draw), list(discard)
        state.energy, state.no_draw, state.rng = 0, blocked, RNG(seed)
        assert PlayCard(0) in legal_actions(state)
        after = step(state, PlayCard(0))
        cases.append({"key": card.key, "held": held, "blocked": blocked, "seed": seed,
                      "draw": draw, "discard": discard,
                      "after": {"hand": after.hand, "draw": after.draw_pile,
                                "discard": after.discard_pile, "energy": after.energy,
                                "rng_state": after.rng.state}})
    return {"schema_version": 1, "reference": "cards.impatience; legal_actions and step/PlayCard",
            "classification": "python_catalog_parity", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/impatience.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
