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


def copy_play_fixtures(parent_cards=None):
    """Actual transient-copy resolution, optionally through named X-cost history-copy parents."""
    from spire_rl.game.rng import RNG
    probes = {
        "attack": CardDefinition("probe", 2, (Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),), card_kind=CardKind.ATTACK),
        "skill": CardDefinition("probe", 2, (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),), card_kind=CardKind.SKILL),
        "exhaust": CardDefinition("probe", 2, (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),), card_kind=CardKind.SKILL, exhaust=True),
        "rebound": CardDefinition("probe", 2, (Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),), card_kind=CardKind.ATTACK, rebound=True),
        "draw": CardDefinition("probe", 2, (Effect(EffectType.DRAW_CARDS, 1, Target.SELF),), card_kind=CardKind.SKILL),
        "ineligible": CardDefinition("probe", 2, (), card_kind=CardKind.ATTACK, copyable=False),
        "history": CardDefinition("probe", 2, (Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),), card_kind=CardKind.ATTACK, copyable=False, copyable_by_history=True),
        "unreplayable": CardDefinition("probe", 2, (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),), card_kind=CardKind.SKILL, replayable=False),
        "power": CardDefinition("probe", 2, (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),), card_kind=CardKind.POWER, power=True),
    }
    profiles = ((0, 0, 0, 0, 0, 0, 0, 100), (3, 2, 2, 1, 1, 3, 19, 1), (0, 2, 0, 1, 0, 3, 0, 100))
    cases = []
    parents = [(None, None)]
    if parent_cards:
        parents = []
        for name in parent_cards:
            module = importlib.import_module(f"spire_rl.game.content.board_game.cards.{name}")
            parents.extend((name, parent) for parent in (module.CARD, module.UPGRADED))
    for (name, parent), (mode, card), profile, draw_size, seed in itertools.product(parents, probes.items(), profiles, (0, 1), (0, 42)):
        energy, miracles, strength, weak, vulnerable, enemy_block, block, hp = profile
        cards = {card.key: card, "tail": CardDefinition("tail", 0, (), card_kind=CardKind.SKILL)}
        state = new_game(deck=(), cards=cards, player_hp=10, enemy_hp=hp, enemy_attack=0)
        state.hand, state.discard_pile, state.draw_pile = [], [card.key], ["tail"] * draw_size
        if card.power:
            state.discard_pile, state.active_powers = [], [card.key]
        elif card.exhaust:
            state.discard_pile, state.exhaust_pile = [], [card.key]
        elif card.rebound:
            state.discard_pile = []
            state.draw_pile.append(card.key)
        state.played_cards_this_turn = (card,)
        state.cards_played_this_turn = 1
        state.attacks_played_this_turn = int(card.is_attack)
        state.energy, state.miracles, state.player_strength, state.player_weak = energy, miracles, strength, weak
        state.enemy_vulnerable, state.enemy_block, state.block, state.rng = vulnerable, enemy_block, block, RNG(seed)
        allowed = True
        if parent:
            state.cards[parent.key] = parent
            state.hand = [parent.key]
            state.energy = energy = max(2, energy)
            action = PlayCard(0, x_energy=2)
            allowed = action in legal_actions(state)
            if allowed:
                state = step(state, action)
        else:
            _resolve(state, Effect(EffectType.PLAY_COPY_LAST_CARD_AT_X_COST, 1, Target.SELF), x_energy=2)
        cases.append({"parent": parent.key if parent else None, "allowed": allowed, "mode": mode, "energy": energy, "miracles": miracles, "strength": strength, "weak": weak,
            "vulnerable": vulnerable, "enemy_block": enemy_block, "block": block, "hp": hp, "draw_size": draw_size, "seed": seed,
            "after": {"energy": state.energy, "miracles": state.miracles, "block": min(20, state.block), "python_block": state.block,
                "hp": state.enemy_hp, "enemy_block": 0 if state.enemy_hp == 0 else state.enemy_block,
                "vulnerable": 0 if state.enemy_hp == 0 else state.enemy_vulnerable, "weak": state.player_weak,
                "hand": state.hand, "draw": state.draw_pile, "discard": state.discard_pile, "exhaust": state.exhaust_pile,
                "powers": state.active_powers, "cards_played": state.cards_played_this_turn - 1, "attacks_played": state.attacks_played_this_turn - int(card.is_attack),
                "skills_played": sum(played.is_skill for played in state.played_cards_this_turn[1:]), "rng_state": state.rng.state}})
    return {"schema_version": 1, "reference": "actual transient-copy effect and _resolve_played_card, or named parent PlayCard when requested; explicit known-history checkpoint, fixed costs; virtual cleanup vanishes as source convention; official Block cap/defeat cleanup", "cases": cases}


def replay_grant_fixtures():
    """Actual named source grants and PlayCard/ReplayCard, using nonterminal fixed-cost probes."""
    from spire_rl.game import ReplayCard
    from spire_rl.game.content.board_game.powers.double_attack import POWER as DOUBLE
    from spire_rl.game.content.board_game.powers.triple_attack import POWER as TRIPLE
    from spire_rl.game.content.board_game.powers.burst import POWER as BURST
    cases = []
    for kind, copyable, replayable, double, triple, skill, block in itertools.product(
            (CardKind.ATTACK, CardKind.SKILL), (False, True), (False, True), range(3), range(2), range(3), (0, 19)):
        effects = (Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),) if kind == CardKind.ATTACK else (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),)
        card = CardDefinition("probe", 1, effects, card_kind=kind, copyable=copyable, replayable=replayable)
        state = new_game(deck=(), cards={card.key: card}, enemy_hp=100, enemy_attack=0)
        state.hand, state.energy, state.block = [card.key], 3, block
        for power, amount in ((DOUBLE, double), (TRIPLE, triple), (BURST, skill)):
            if amount:
                _resolve(state, Effect(EffectType.APPLY_POWER, amount, Target.SELF, power=power))
        state = step(state, PlayCard(0))
        while state.pending_skill_replay is not None or state.pending_attack_replay is not None:
            actions = [a for a in legal_actions(state) if isinstance(a, ReplayCard)]
            assert actions
            state = step(state, actions[0])
        cases.append({"kind": kind.name.lower(), "copyable": copyable, "replayable": replayable,
            "double": double, "triple": triple, "skill": skill, "block": block,
            "after": {"hp": state.enemy_hp, "block": min(20, state.block), "python_block": state.block,
                "energy": state.energy, "discard": state.discard_pile, "cards_played": state.cards_played_this_turn,
                "attacks_played": state.attacks_played_this_turn,
                "double": state.attack_replays, "triple": state.triple_attack_replays, "skill": state.skill_replays}})
    return {"schema_version": 1, "reference": "actual named source grants and PlayCard/ReplayCard; fixed-cost nonterminal probes, no per-copy target/timing parity claim; official Block cap", "cases": cases}


def history_cost_fixtures(names):
    """Raw base-cost lookup beside an actual corrected copy transition using the copier's own ability cost."""
    from dataclasses import replace
    from spire_rl.game.engine import _effective_card_cost
    from spire_rl.game.rng import RNG
    cases = []
    def snapshot(state):
        return {"hp": state.enemy_hp, "block": state.enemy_block, "weak": state.player_weak,
            "vulnerable": state.enemy_vulnerable, "energy": state.energy, "cards_played": state.cards_played_this_turn,
            "attacks_played": state.attacks_played_this_turn, "discard": state.discard_pile, "rng_state": state.rng.state}
    for name in names:
        module = importlib.import_module(f"spire_rl.game.content.board_game.cards.{name}")
        for card, hurt, cost, seed in itertools.product((module.CARD, module.UPGRADED), (False, True), range(4), (0, 42)):
            state = new_game(deck=(), cards={card.key: card}, enemy_hp=100, enemy_attack=0, player_hp=10)
            state.hand, state.discard_pile, state.played_cards_this_turn = [], [card.key], (card,)
            state.player_lost_hp_this_combat = hurt
            state.player_strength, state.player_weak, state.enemy_vulnerable, state.enemy_block = 2, 1, 1, 3
            state.energy, state.rng = 3, RNG(seed)
            actual_cost = _effective_card_cost(state, card)
            raw = state.clone()
            _resolve(raw, Effect(EffectType.PLAY_COPY_LAST_CARD_AT_X_COST, 1, Target.SELF), x_energy=cost)
            corrected = state.clone()
            corrected.played_cards_this_turn = (replace(card, cost=actual_cost),)
            _resolve(corrected, Effect(EffectType.PLAY_COPY_LAST_CARD_AT_X_COST, 1, Target.SELF), x_energy=cost)
            cases.append({"key": card.key, "hurt": hurt, "cost": cost, "seed": seed,
                "printed_cost": card.cost, "current_cost": actual_cost,
                "python_after": snapshot(raw), "after": snapshot(corrected)})
    return {"schema_version": 1, "reference": "actual named definitions and PLAY_COPY_LAST_CARD_AT_X_COST; raw printed-cost transition retained beside corrected actual transition with history cost replaced by _effective_card_cost; user clarified copying-player own-cost rules", "cases": cases}


def history_fixtures():
    """Actual completed simple card plays, retaining their immutable source history definitions."""
    from spire_rl.game.engine import _last_copyable_card_at_cost
    cases = []
    for order, copyable, replayable in itertools.product(itertools.permutations(("a", "b", "c", "x")), (False, True), (False, True)):
        cards = {
            "a": CardDefinition("a", 2, (), card_kind=CardKind.ATTACK, copyable=copyable, replayable=replayable),
            "b": CardDefinition("b", 1, (), card_kind=CardKind.SKILL, copyable=False, copyable_by_history=True, replayable=False),
            "c": CardDefinition("c", 0, (), card_kind=CardKind.POWER, power=True),
            "x": CardDefinition("x", -1, (), card_kind=CardKind.SKILL),
        }
        state = new_game(deck=(), cards=cards, enemy_hp=100, enemy_attack=0)
        state.hand, state.energy = list(order), 6
        for key in order:
            state = step(state, PlayCard(state.hand.index(key), x_energy=0 if key == "x" else None))
        cases.append({"order": order, "copyable": copyable, "replayable": replayable,
            "history": [{"key": card.key, "cost": card.cost, "kind": card.card_kind.name.lower(),
                "copyable": card.copyable, "replayable": card.replayable, "copyable_by_history": card.copyable_by_history}
                for card in state.played_cards_this_turn],
            "queries": [{"cost": cost, "source": source.key if (source := _last_copyable_card_at_cost(state, cost)) else None} for cost in (-1, 0, 1, 2)],
            "energy": state.energy, "cards_played": state.cards_played_this_turn})
    return {"schema_version": 1, "reference": "actual PlayCard and played_cards_this_turn definitions for completed non-nested simple plays; source printed-cost query retained without choosing native policy", "cases": cases}


def printed_cost_fixtures(names):
    cases = []
    for name in names:
        module = importlib.import_module(f"spire_rl.game.content.board_game.cards.{name}")
        for card in (module.CARD, module.UPGRADED):
            cases.append({"module": name, "key": card.key, "printed_cost": card.cost})
    return {"schema_version": 1, "reference": "actual CardDefinition.cost; independent of temporary payment waivers or conditional cost fields", "cases": cases}


def draw_search_fixtures():
    """Actual draw search activation and legal search actions, without resolving queued plays."""
    from spire_rl.game import ChooseDrawPileCardToPlayTwice
    cases = []
    for kind, copyable, replayable, playable, reverse in itertools.product(CardKind, (False, True), (False, True), (False, True), (False, True)):
        probe = CardDefinition("probe", 2, (), card_kind=kind, power=kind == CardKind.POWER,
            copyable=copyable, replayable=replayable, playable=playable)
        anchor = CardDefinition("anchor", 0, (), card_kind=CardKind.POWER, power=True)
        state = new_game(deck=(), cards={"probe": probe, "anchor": anchor}, enemy_hp=100, enemy_attack=0)
        state.hand, state.draw_pile = [], ["anchor", "probe"] if reverse else ["probe", "anchor"]
        _resolve(state, Effect(EffectType.SEARCH_DRAW_TO_PLAY_TWICE, 1, Target.SELF))
        candidates = sorted(state.draw_pile[a.draw_index] for a in legal_actions(state) if isinstance(a, ChooseDrawPileCardToPlayTwice))
        cases.append({"kind": kind.name.lower(), "copyable": copyable, "replayable": replayable,
            "playable": playable, "draw": state.draw_pile, "candidates": candidates})
    return {"schema_version": 1, "reference": "actual SEARCH_DRAW_TO_PLAY_TWICE and legal ChooseDrawPileCardToPlayTwice actions; contents/candidates only, no queued play", "cases": cases}


def grant_card_fixtures(names, *, remove_active_gate=False):
    """Actual grant cards followed by two ordinary probes, retaining raw active-gate legality."""
    from dataclasses import replace
    from spire_rl.game import ReplayCard
    cases = []
    for name in names:
        module = importlib.import_module(f"spire_rl.game.content.board_game.cards.{name}")
        for original, preload, kind, block in itertools.product((module.CARD, module.UPGRADED), range(3), (CardKind.ATTACK, CardKind.SKILL), (0, 19)):
            power = next(effect.power for effect in original.effects if effect.type == EffectType.APPLY_POWER)
            effects = (Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),) if kind == CardKind.ATTACK else (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),)
            probes = {key: CardDefinition(key, 1, effects, card_kind=kind) for key in ("one", "two")}
            card = replace(original, blocked_by_power=None) if remove_active_gate else original
            state = new_game(deck=(), cards={original.key: original, **probes}, enemy_hp=100, enemy_attack=0)
            state.hand, state.energy, state.block = [original.key, "one", "two"], 6, block
            if preload:
                _resolve(state, Effect(EffectType.APPLY_POWER, preload, Target.SELF, power=power))
            raw_legal = PlayCard(0) in legal_actions(state)
            state.cards[card.key] = card
            played = PlayCard(0) in legal_actions(state)
            if played:
                state = step(state, PlayCard(0))
            snapshots = []
            for key in ("one", "two"):
                state = step(state, PlayCard(state.hand.index(key)))
                while state.pending_skill_replay is not None or state.pending_attack_replay is not None:
                    state = step(state, next(a for a in legal_actions(state) if isinstance(a, ReplayCard)))
                snapshots.append({"hp": state.enemy_hp, "block": min(20, state.block), "python_block": state.block,
                    "energy": state.energy, "stacks": state.power_stacks.get(power.key, 0),
                    "hand": state.hand, "discard": state.discard_pile,
                    **({"exhaust": state.exhaust_pile} if state.exhaust_pile else {}),
                    "cards_played": state.cards_played_this_turn,
                    "attacks_played": state.attacks_played_this_turn})
            cases.append({"module": name, "key": card.key, "preload": preload, "kind": kind.name.lower(),
                "block": block, "raw_python_parent_legal": raw_legal, "parent_legal": played,
                "has_active_gate": original.blocked_by_power is not None,
                "active_gate_removed": remove_active_gate, "after_probes": snapshots})
    return {"schema_version": 1, "reference": "actual grant cards/Power plus PlayCard/ReplayCard; raw legality retained beside optional explicit active-gate removal; official Block cap", "cases": cases}


def metadata_fixtures(names):
    """Named source definition metadata, independent of native declarations."""
    cases = []
    for name in names:
        module = importlib.import_module(f"spire_rl.game.content.board_game.cards.{name}")
        cards = [module.CARD]
        if module.CARD.upgrade:
            cards.append(module.CARD.upgrade)
        for card in cards:
            cases.append({"key": card.key, "module": name, "rarity": card.rarity.name.lower() if card.rarity else None,
                "kind": card.kind.name.lower(), "cost": card.cost,
                "purgeable": card.purgeable, "copyable": card.copyable, "replayable": card.replayable,
                "copyable_by_history": card.copyable_by_history})
    return {"schema_version": 1, "reference": "actual named CardDefinition metadata; rarity from existing Python card_rarity_catalog, not freshly verified printed evidence", "cases": cases}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--powers", nargs="+")
    parser.add_argument("--eligibility", action="store_true")
    parser.add_argument("--copies", action="store_true")
    parser.add_argument("--replays", action="store_true")
    parser.add_argument("--grant-cards", nargs="+")
    parser.add_argument("--search", action="store_true")
    parser.add_argument("--printed-costs", nargs="+")
    parser.add_argument("--history", action="store_true")
    parser.add_argument("--history-cost-cards", nargs="+")
    parser.add_argument("--copy-cards", nargs="+")
    parser.add_argument("--metadata-cards", nargs="+")
    parser.add_argument("--remove-active-gate", action="store_true")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if sum((args.eligibility, args.copies, args.replays, args.search, args.history, bool(args.history_cost_cards), bool(args.copy_cards), bool(args.metadata_cards), bool(args.printed_costs), bool(args.powers), bool(args.grant_cards))) != 1:
        parser.error("select exactly one fixture mode")
    if args.remove_active_gate and not args.grant_cards:
        parser.error("--remove-active-gate requires --grant-cards")
    data = metadata_fixtures(args.metadata_cards) if args.metadata_cards else copy_play_fixtures(args.copy_cards) if args.copy_cards else history_cost_fixtures(args.history_cost_cards) if args.history_cost_cards else history_fixtures() if args.history else printed_cost_fixtures(args.printed_costs) if args.printed_costs else draw_search_fixtures() if args.search else grant_card_fixtures(args.grant_cards, remove_active_gate=args.remove_active_gate) if args.grant_cards else replay_grant_fixtures() if args.replays else copy_play_fixtures() if args.copies else eligibility_fixtures() if args.eligibility else fixtures(args.powers)
    args.output.write_text(json.dumps(data, separators=(",", ":")) + "\n")
