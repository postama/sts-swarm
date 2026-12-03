"""Shared resource, fixed/X-payment and token-use replay fixtures."""
import argparse
import itertools
import json
from pathlib import Path
from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, UseMiracle, legal_actions, new_game, step
from spire_rl.game.engine import _resolve


def snapshot(state):
    return {"energy": state.energy, "miracles": state.miracles, "block": state.block,
            "hand": state.hand, "discard": state.discard_pile, "rng_state": state.rng.state}


def fixtures(resource):
    if resource != "miracles":
        raise ValueError(resource)
    gains, payments, uses = [], [], []
    for energy, tokens, amount in itertools.product((0, 3, 6), (0, 1, 4, 5), (0, 1, 3, 8)):
        card = CardDefinition("gain", 0, (Effect(EffectType.GAIN_MIRACLES, amount, Target.SELF),))
        initial = new_game(deck=(), cards={"gain": card}, enemy_hp=40, enemy_attack=0)
        initial.hand, initial.energy, initial.miracles = ["gain"], energy, tokens
        ordinary = initial.clone()
        _resolve(ordinary, Effect(EffectType.GAIN_MIRACLES, amount, Target.SELF))
        python_card = snapshot(step(initial, PlayCard(0)))
        gains.append({"energy": energy, "tokens": tokens, "amount": amount,
                      "direct": snapshot(ordinary), "python_card": python_card,
                      "card": {**python_card, "energy": energy}})
    for energy, tokens, cost in itertools.product((0, 1, 3, 6), (0, 1, 3, 5), (0, 1, 3, 7, -1)):
        card = CardDefinition("pay", cost, (Effect(EffectType.GAIN_BLOCK, 0, Target.SELF, x_amount_per_energy=1),) if cost == -1 else ())
        initial = new_game(deck=(), cards={"pay": card}, enemy_hp=40, enemy_attack=0)
        initial.hand, initial.energy, initial.miracles = ["pay"], energy, tokens
        actions = [a for a in legal_actions(initial) if isinstance(a, PlayCard)]
        payments.append({"energy": energy, "tokens": tokens, "cost": cost,
                         "outcomes": [{"x": a.x_energy, "after": snapshot(step(initial, a))} for a in actions]})
    for energy, tokens in itertools.product((0, 3, 6), (0, 1, 5)):
        initial = new_game(deck=(), enemy_hp=40, enemy_attack=0)
        initial.energy, initial.miracles = energy, tokens
        legal = UseMiracle() in legal_actions(initial)
        uses.append({"energy": energy, "tokens": tokens, "legal": legal,
                     "after": snapshot(step(initial, UseMiracle())) if legal else None})
    return {"schema_version": 1, "reference": "Python _resolve, legal_actions, PlayCard and UseMiracle; no relic execution", "gains": gains, "payments": payments, "uses": uses}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("resource", choices=("miracles",))
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    args.output.write_text(json.dumps(fixtures(args.resource), separators=(",", ":")) + "\n")
