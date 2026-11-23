"""Parameterized Power card-play policy fixtures: cost, consumption and cleanup."""
import argparse
import importlib
import itertools
import json
from pathlib import Path
from spire_rl.game import CardDefinition, CardKind, Effect, EffectType, PlayCard, Target, legal_actions, new_game, step
from spire_rl.game.engine import _resolve


def snapshot(state, power_key):
    return {"energy": state.energy, "miracles": state.miracles, "block": state.block,
            "hand": state.hand, "discard": state.discard_pile, "exhaust": state.exhaust_pile,
            "powers": state.active_powers, "stacks": state.power_stacks.get(power_key, 0)}


def fixtures(names):
    cases = []
    for name in names:
        power = None if name == "hand_free" else importlib.import_module(f"spire_rl.game.content.board_game.powers.{name}").POWER
        for kind, cost, energy, miracles in itertools.product((CardKind.ATTACK, CardKind.SKILL, CardKind.POWER), (0, 2, -1), (0, 2), (0, 1)):
            effects = (Effect(EffectType.GAIN_BLOCK, 0, Target.SELF, x_amount_per_energy=1),) if cost == -1 else ()
            probe = CardDefinition("probe", cost, effects, card_kind=kind, power=kind == CardKind.POWER)
            state = new_game(deck=(), cards={"probe": probe}, enemy_hp=100, enemy_attack=0)
            state.hand, state.energy, state.miracles = ["probe"], energy, miracles
            if power is None:
                _resolve(state, Effect(EffectType.MAKE_CURRENT_HAND_FREE, 0, Target.SELF))
            else:
                _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=power))
            actions = [a for a in legal_actions(state) if isinstance(a, PlayCard)]
            cases.append({"policy": name, "kind": kind.name.lower(), "cost": cost, "energy": energy,
                          "miracles": miracles, "outcomes": [{"x": a.x_energy, "after": snapshot(step(state, a), power.key if power else None)} for a in actions]})
    return {"schema_version": 1, "reference": "actual named Power definitions; APPLY_POWER, legal_actions and PlayCard with synthetic typed cards", "cases": cases}


def eligibility_fixtures():
    """Actual source predicates and history lookup for all typed eligibility flags."""
    from spire_rl.game.engine import _can_play_twice, _last_copyable_card_at_cost
    cases = []
    for kind, copyable, replayable, by_history, playable in itertools.product(CardKind, (False, True), (False, True), (False, True), (False, True)):
        card = CardDefinition("probe", 2, (), card_kind=kind, power=kind == CardKind.POWER,
            copyable=copyable, replayable=replayable, copyable_by_history=by_history, playable=playable)
        state = new_game(deck=(), cards={card.key: card}, enemy_hp=100, enemy_attack=0)
        state.played_cards_this_turn = (card,)
        cases.append({"kind": kind.name.lower(), "copyable": copyable, "replayable": replayable,
            "copyable_by_history": by_history, "playable": playable, "replay_eligible": _can_play_twice(card),
            "history_copy_eligible": _last_copyable_card_at_cost(state, 2) is not None})
    return {"schema_version": 1, "reference": "actual _can_play_twice and _last_copyable_card_at_cost, all card kinds and boolean traits; no virtual-copy execution", "cases": cases}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--powers", nargs="+")
    parser.add_argument("--eligibility", action="store_true")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if args.eligibility and args.powers:
        parser.error("select either --eligibility or --powers")
    if not args.eligibility and not args.powers:
        parser.error("--powers or --eligibility is required")
    data = eligibility_fixtures() if args.eligibility else fixtures(args.powers)
    args.output.write_text(json.dumps(data, separators=(",", ":")) + "\n")
