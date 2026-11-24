"""Reference basic card transfers, excluding intrinsic hooks and choice scheduling."""
import argparse
import importlib
import itertools
import json
from pathlib import Path

from spire_rl.game import CardDefinition, Effect, EffectType, Target, new_game
from spire_rl.game.engine import _discard_chosen_hand, _resolve


def fixtures():
    cases = []
    scenarios = [
        ("hand", "exhaust", "effect", EffectType.EXHAUST_CHOSEN_CARDS),
        ("hand", "discard", "manual_discard", None),
        ("discard", "draw", "effect", EffectType.MOVE_CHOSEN_DISCARD_TO_DRAW_TOP),
        ("discard", "hand", "effect", EffectType.MOVE_CHOSEN_DISCARD_TO_HAND),
        ("exhaust", "hand", "effect", EffectType.RETURN_CHOSEN_EXHAUST_TO_HAND),
    ]
    for source, destination, reason, effect in scenarios:
        for index in range(3):
            piles = {"hand": ["h"], "draw": ["d"], "discard": ["x"], "exhaust": ["e"]}
            piles[source] = ["a", "b", "c"]
            # Recovery auto-selects the single eligible copy in the Python implementation.
            chosen = piles[source][index]
            cards = {
                key: CardDefinition(key, 0, (), recoverable_from_exhaust=key == chosen)
                for key in {key for pile in piles.values() for key in pile}
            }
            state = new_game(deck=(), cards=cards, enemy_hp=10, enemy_attack=0)
            state.hand = list(piles["hand"])
            state.draw_pile = list(piles["draw"])
            state.discard_pile = list(piles["discard"])
            state.exhaust_pile = list(piles["exhaust"])
            state.retained_hand_indices = set(range(len(state.hand)))
            if effect is None:
                _discard_chosen_hand(state, (index,))
            else:
                _resolve(state, Effect(effect, 1, Target.SELF),
                         chosen_hand_indices=(index,), chosen_discard_index=index)
            cases.append({
                "from": source, "to": destination, "reason": reason, "copy": chosen,
                "before": piles,
                "after": {"hand": state.hand, "draw": state.draw_pile,
                          "discard": state.discard_pile, "exhaust": state.exhaust_pile},
                "retained": sorted(state.hand[i] for i in state.retained_hand_indices),
            })
    return {"schema_version": 1, "reference": "engine._resolve/_discard_chosen_hand",
            "classification": "python_parity", "cases": cases}


def supply_fixtures(names):
    """Actual source acquisitions; retain unlimited Python beside user-clarified finite supply."""
    from spire_rl.game.rng import RNG
    cases = []
    for name in names:
        card = importlib.import_module(f"spire_rl.game.content.board_game.cards.{name}").CARD
        for amount, available, draw_size, seed in itertools.product((0, 1, 2, 10), (0, 1, 2, 10), (0, 2), (0, 42)):
            idle = CardDefinition("idle", 0, ())
            state = new_game(deck=(), cards={"idle": idle}, enemy_hp=100, enemy_attack=0)
            state.hand, state.draw_pile, state.discard_pile = [], ["idle"] * draw_size, []
            state.rng = RNG(seed)
            raw = state.clone()
            _resolve(raw, Effect(EffectType.ADD_TO_DRAW_TOP, amount, Target.SELF, card=card))
            gained = min(amount, available)
            _resolve(state, Effect(EffectType.ADD_TO_DRAW_TOP, gained, Target.SELF, card=card))
            cases.append({"key": card.key, "amount": amount, "available": available, "gained": gained, "draw_size": draw_size,
                          "seed": seed, "draw": state.draw_pile, "python_draw": raw.draw_pile, "rng_state": state.rng.state})
    return {"schema_version": 1, "reference": "actual ADD_TO_DRAW_TOP with named definitions; unlimited raw Python retained beside user-clarified partial gain using only available physical copies",
            "cases": cases}


def acquiring_card_fixtures(names):
    """Actual named parent plays; preserve raw post-victory acquisition beside correction."""
    from spire_rl.game import ChooseEnemyTarget, PlayCard, legal_actions, step
    from spire_rl.game.rng import RNG
    cases = []
    for name in names:
        module = importlib.import_module(f"spire_rl.game.content.board_game.cards.{name}")
        for card, modifiers, hp, block, dexterity, seed in itertools.product((module.CARD, module.UPGRADED),
            ((0, 0, 0, 0), (2, 1, 1, 3), (8, 0, 3, 0)), (1, 40), (0, 19), (0, 2), (0, 42)):
            strength, weak, vulnerable, enemy_block = modifiers
            cards = {k: CardDefinition(k, 0, ()) for k in ("held", "old", "old-discard")}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, player_hp=10, enemy_hp=hp, enemy_attack=0)
            state.hand, state.draw_pile, state.discard_pile = [card.key, "held"], ["old"], ["old-discard"]
            state.energy, state.block, state.player_dexterity, state.rng = 3, block, dexterity, RNG(seed)
            state.player_strength, state.player_weak, state.enemy_vulnerable, state.enemy_block = strength, weak, vulnerable, enemy_block
            after = step(state, PlayCard(0))
            while targets := [a for a in legal_actions(after) if isinstance(a, ChooseEnemyTarget)]:
                after = step(after, targets[0])
            corrected_draw = ["old"] if card.is_attack and after.enemy_hp == 0 else after.draw_pile
            cases.append({"key": card.key, "seed": seed, "before": {"hp": hp, "block": block, "dexterity": dexterity,
                "strength": strength, "weak": weak, "vulnerable": vulnerable, "enemy_block": enemy_block},
                "after": {"hp": after.enemy_hp, "enemy_block": 0 if after.enemy_hp == 0 else after.enemy_block,
                    "vulnerable": 0 if after.enemy_hp == 0 else after.enemy_vulnerable,
                    "weak": after.player_weak, "energy": after.energy, "block": min(20, after.block), "python_block": after.block,
                    "draw": corrected_draw, "python_draw": after.draw_pile, "hand": after.hand,
                    "discard": after.discard_pile, "exhaust": after.exhaust_pile,
                    "cards": after.cards_played_this_turn, "attacks": after.attacks_played_this_turn, "rng_state": after.rng.state}})
    return {"schema_version": 1, "reference": "actual named cards and step/PlayCard; sufficient physical Daze supply assumed; raw Python acquisition after victory retained beside official immediate-victory correction; Block cap and defeat-token cleanup corrections; solo ANY_PLAYER source approximation",
            "cases": cases}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--supply-cards", nargs="+")
    source.add_argument("--gain-cards", nargs="+")
    parser.add_argument("--output", type=Path, default=Path(__file__).resolve().parents[1] / "elixir/test/fixtures/card_move.json")
    args = parser.parse_args()
    data = acquiring_card_fixtures(args.gain_cards) if args.gain_cards else supply_fixtures(args.supply_cards) if args.supply_cards else fixtures()
    args.output.write_text(json.dumps(data, separators=(",", ":")) + "\n")
