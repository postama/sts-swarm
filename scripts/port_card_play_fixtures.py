"""Base card lifecycle comparisons; statuses, intrinsic hooks and phases are separate ports."""
import json
from pathlib import Path

from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, PlayCard, Target,
                           legal_actions, new_game, step)
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    scenarios = [
        ("damage", 1, "attack", "enemy", "discard", [("damage", 3, "enemy")]),
        ("draw", 1, "skill", "none", "discard", [("draw", 3, "self")]),
        ("exhaust", 1, "skill", "none", "exhaust", [("draw", 1, "self")]),
        ("power", 1, "power", "none", "powers", [("gain_block", 2, "self")]),
        ("rebound", 1, "skill", "none", "draw", [("gain_block", 2, "self")]),
        ("lose_hp", 1, "skill", "none", "discard", [("lose_hp", 2, "self"), ("heal", 5, "self")]),
        ("kill", 1, "attack", "enemy", "discard", [("damage", 10, "enemy"), ("gain_block", 3, "self")]),
    ]
    effect_types = {"damage": EffectType.DEAL_DAMAGE, "draw": EffectType.DRAW_CARDS,
                    "gain_block": EffectType.GAIN_BLOCK, "lose_hp": EffectType.LOSE_HP, "heal": EffectType.HEAL}
    for name, cost, kind, target, destination, effects in scenarios:
        for energy in (0, 1, 3):
            for seed in (0, 42):
                body = tuple(Effect(effect_types[op], amount, Target.ENEMY if side == "enemy" else Target.SELF)
                             for op, amount, side in effects)
                card = CardDefinition("play", cost, body, card_kind=CardKind[kind.upper()],
                                      exhaust=destination == "exhaust", power=destination == "powers",
                                      rebound=destination == "draw")
                cards = {key: CardDefinition(key, 0, (), card_kind=CardKind.SKILL)
                         for key in ("idle", "a", "b", "c")}
                cards[card.key] = card
                cards["locked"] = CardDefinition("locked", 0, (), playable=False, card_kind=CardKind.STATUS)
                state = new_game(deck=(), cards=cards, enemy_hp=5, enemy_attack=0, player_hp=2,
                                 player_max_hp=10)
                state.hand = ["play", "idle", "locked"]
                state.draw_pile = ["a"]
                state.discard_pile = ["b", "c"]
                state.energy = energy
                state.rng = RNG(seed)
                legal = [state.hand[action.hand_index] for action in legal_actions(state)
                         if isinstance(action, PlayCard)]
                result = step(state, PlayCard(0)) if "play" in legal else state
                correction = {}
                if "play" in legal and name == "lose_hp":
                    correction = {"player_hp": 0, "winner": "enemy"}
                elif "play" in legal and name == "kill":
                    correction = {"block": 0}
                cases.append({"name": name, "cost": cost, "kind": kind, "target": target,
                              "destination": destination, "effects": effects, "energy": energy, "seed": seed,
                              "legal": legal, "played": "play" in legal,
                              "classification": "official_rule_correction" if correction else "python_parity",
                              "correction": correction,
                              "after": {"player_hp": result.player_hp, "block": result.block,
                                        "enemy_hp": result.enemy_hp, "enemy_block": result.enemy_block,
                                        "energy": result.energy, "hand": result.hand,
                                        "draw": result.draw_pile, "discard": result.discard_pile,
                                        "exhaust": result.exhaust_pile, "powers": result.active_powers,
                                        "rng_state": result.rng.state, "winner": result.winner}})
    return {"schema_version": 1, "reference": "engine.legal_actions and step/PlayCard", "cases": cases}


def queued_fixtures(parent_cards=None, *, exhaust_options=(False, True)):
    """Actual draw/queue/order/free-play paths, optionally begun by real catalog cards."""
    from itertools import product
    from spire_rl.game import ChooseAutoplayOrder, PlayQueuedCard
    from spire_rl.game.engine import _resolve
    from spire_rl.game.content.board_game.cards.dazed import CARD as DAZED
    probes = {
        "attack": CardDefinition("probe", 2, (Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),), card_kind=CardKind.ATTACK),
        "skill": CardDefinition("probe", 2, (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),), card_kind=CardKind.SKILL),
        "power": CardDefinition("probe", 2, (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),), power=True, card_kind=CardKind.POWER),
        "x": CardDefinition("probe", -1, (Effect(EffectType.GAIN_BLOCK, 0, Target.SELF, x_amount_per_energy=1),), card_kind=CardKind.SKILL),
        "condition": CardDefinition("probe", 0, (), requires_empty_draw_pile=True, card_kind=CardKind.SKILL),
        "status": CardDefinition("probe", 0, (), playable=False, card_kind=CardKind.STATUS),
        "curse": CardDefinition("probe", 0, (), playable=False, card_kind=CardKind.CURSE),
        "dazed": DAZED,
    }
    def snapshot(state):
        return {"enemy_hp": state.enemy_hp, "vulnerable": state.enemy_vulnerable, "weak": state.player_weak,
            "energy": state.energy, "block": min(20, state.block), "hand": state.hand,
            "draw": state.draw_pile, "discard": state.discard_pile, "exhaust": state.exhaust_pile,
            "powers": state.active_powers, "cards_played": state.cards_played_this_turn,
            "attacks_played": state.attacks_played_this_turn, "rng_state": state.rng.state, "supply": []}
    cases = []
    for (kind, probe), source, blocked, exhaust, energy, seed, parent in product(
        probes.items(), ("draw", "shuffle", "empty"), (False, True), exhaust_options,
        (0, 3), (0, 42), parent_cards or (None,)
    ):
        cards = {probe.key: probe, "tail": CardDefinition("tail", 0, (), card_kind=CardKind.SKILL)}
        if parent:
            cards[parent.key] = parent
        state = new_game(deck=(), cards=cards, enemy_hp=100, enemy_attack=0)
        state.hand = [parent.key] if parent else []
        state.draw_pile = ["tail", probe.key] if source == "draw" else []
        state.discard_pile = [probe.key] if source == "shuffle" else []
        state.energy, state.no_draw, state.rng = energy, blocked, RNG(seed)
        state.player_strength, state.player_weak, state.enemy_vulnerable = 2, 1, 1
        played = parent is None or PlayCard(0) in legal_actions(state)
        if parent and played:
            after = step(state, PlayCard(0))
        else:
            after = state.clone()
            if played:
                _resolve(after, Effect(EffectType.DRAW_AND_QUEUE_PLAY, 1, Target.SELF, exhaust_queued_played=exhaust))
        queued = bool(after.pending_autoplay_cards)
        if queued:
            action = ChooseAutoplayOrder((0,))
            assert action in legal_actions(after)
            after = step(after, action)
            actions = [a for a in legal_actions(after) if isinstance(a, PlayQueuedCard)]
            assert len(actions) == 1
            after = step(after, actions[0])
        raw = snapshot(after)
        expected = {**raw, "discard": list(raw["discard"])}
        if queued and kind == "dazed":
            expected["discard"].remove(probe.key)
            expected["supply"] = [probe.key]
        if parent and queued and parent.key in expected["discard"]:
            # The original remains being played until its immediate nested play ends.
            expected["discard"].remove(parent.key)
            expected["discard"].append(parent.key)
        cases.append({"kind": kind, "key": probe.key, "source": source, "blocked": blocked,
            "exhaust_after_play": exhaust, "energy": energy, "seed": seed, "parent": parent.key if parent else None,
            "played": played, "queued": queued, "python_after": raw, "after": expected,
            "classification": "official_daze_exhaust_correction" if queued and kind == "dazed" else "official_nested_cleanup_order_correction" if expected["discard"] != raw["discard"] else "python_parity"})
    return {"schema_version": 1, "reference": "actual DRAW_AND_QUEUE_PLAY, ChooseAutoplayOrder and legal PlayQueuedCard; optional actual parent cards; official v2.30 p.18 Daze correction", "cases": cases}


if __name__ == "__main__":
    import argparse
    import importlib
    parser = argparse.ArgumentParser()
    parser.add_argument("--queued", action="store_true")
    parser.add_argument("--card", choices=("havoc",))
    args = parser.parse_args()
    if args.card:
        module = importlib.import_module(f"spire_rl.game.content.board_game.cards.{args.card}")
        data, name = queued_fixtures((module.CARD, module.UPGRADED), exhaust_options=(True,)), args.card
    else:
        data, name = (queued_fixtures(), "queued_plays") if args.queued else (fixtures(), "card_play")
    destination = Path(__file__).resolve().parents[1] / f"elixir/test/fixtures/{name}.json"
    destination.write_text(json.dumps(data, separators=(",", ":")) + "\n")
