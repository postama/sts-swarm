"""Actual Clash/Signature Move legal actions over typed hands and up-front costs."""
import argparse
import importlib
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, CardKind, PlayCard, legal_actions, new_game, step

HANDS = ((), (CardKind.ATTACK,), (CardKind.SKILL,), (CardKind.POWER,), (CardKind.STATUS,),
         (CardKind.CURSE,), (CardKind.ATTACK, CardKind.SKILL), (CardKind.ATTACK, CardKind.ATTACK))


def fixtures(name):
    module = importlib.import_module(f"spire_rl.game.content.board_game.cards.{name}")
    cases = []
    for card in (module.CARD, module.UPGRADED):
        for kinds, energy, modifiers, block in product(HANDS, (0, 2), ((0, 0, 0), (2, 1, 1)), (0, 3)):
            held = [{"copy": f"held-{i}", "kind": kind.name.lower(), "strike": name == "perfected_strike" and kind == CardKind.ATTACK} for i, kind in enumerate(kinds)]
            cards = {record["copy"]: CardDefinition(record["copy"], 0, (), card_kind=kind, power=kind == CardKind.POWER, strike=record["strike"])
                     for record, kind in zip(held, kinds)}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, enemy_hp=40, enemy_attack=0)
            state.hand, state.energy = [card.key] + [record["copy"] for record in held], energy
            strength, weak, vulnerable = modifiers
            state.player_strength, state.player_weak = strength, weak
            state.enemy_vulnerable, state.enemy_block = vulnerable, block
            played = PlayCard(0) in legal_actions(state)
            after = step(state, PlayCard(0)) if played else state
            copies = lambda pile: ["copy" if key == card.key else key for key in pile]
            cases.append({"key": card.key, "held": held, "energy": energy, "strength": strength,
                          "weak": weak, "vulnerable": vulnerable, "block": block, "played": played,
                          "after": {"hp": after.enemy_hp, "block": after.enemy_block,
                                    "weak": after.player_weak, "vulnerable": after.enemy_vulnerable,
                                    "energy": after.energy, "hand": copies(after.hand), "discard": copies(after.discard_pile)}})
    return {"schema_version": 1, "reference": f"cards.{name}; legal_actions and step/PlayCard", "cases": cases}


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("card", choices=("perfected_strike", "clash", "signature_move"))
    args = parser.parse_args()
    destination = Path(__file__).resolve().parents[1] / f"elixir/test/fixtures/{args.card}.json"
    destination.write_text(json.dumps(fixtures(args.card), indent=2) + "\n")
