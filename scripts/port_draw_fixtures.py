"""Draw primitive parity via Python's draw helper, with no card triggers."""
import json
from pathlib import Path

from spire_rl.game import CardDefinition, new_game
from spire_rl.game.engine import _draw
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    cards = {key: CardDefinition(key, 0, ()) for key in ("a", "b", "c", "d")}
    for seed in (0, 42, -1):
        for draw, discard in (([], []), (["a", "b"], ["c", "d"]), ([], ["a", "b", "c"])):
            for count in (0, 1, 3, 8):
                state = new_game(deck=("a",), cards=cards, enemy_attack=0, hand_size=1)
                state.hand = []
                state.draw_pile = list(draw)
                state.discard_pile = list(discard)
                state.rng = RNG(seed)
                drawn = _draw(state, count)
                cases.append({"seed": seed, "draw": draw, "discard": discard, "count": count,
                              "cards": list(drawn), "after_draw": state.draw_pile,
                              "after_discard": state.discard_pile, "after_hand": state.hand,
                              "rng_state": state.rng.state})
    return {"schema_version": 1, "reference": "game.engine._draw (without triggers)", "cases": cases}


def branch_fixtures(card_definitions=None, *, reference="generic draw-one Skill-Block probe"):
    """Shared actual plays across drawn kinds, empty/blocked draws and reshuffles."""
    from itertools import product
    from spire_rl.game import CardKind, Effect, EffectType, PlayCard, Target, step
    if card_definitions is None:
        card_definitions = (CardDefinition("probe", 0, (
            Effect(EffectType.DRAW_ONE_GAIN_BLOCK_IF_SKILL, 1, Target.SELF),
        ), card_kind=CardKind.SKILL),)
    cases = []
    for card, kind, zone, blocked, block, dexterity, seed in product(
        card_definitions, CardKind, ("draw", "discard", "empty"), (False, True),
        (0, 19), (0, 2), (0, 42)
    ):
        drawn = CardDefinition("drawn", 0, (), card_kind=kind)
        state = new_game(deck=(), cards={card.key: card, "drawn": drawn}, player_hp=10, enemy_hp=100, enemy_attack=0)
        state.hand, state.draw_pile, state.discard_pile = [card.key], ["drawn"] if zone == "draw" else [], ["drawn"] if zone == "discard" else []
        state.energy, state.block, state.player_dexterity, state.no_draw, state.rng = 0, block, dexterity, blocked, RNG(seed)
        done = step(state, PlayCard(0))
        cases.append({"key": card.key, "kind": kind.name.lower(), "zone": zone, "blocked": blocked,
            "block": block, "dexterity": dexterity, "seed": seed,
            "after": {"block": min(20, done.block), "python_block": done.block,
                "hand": done.hand, "draw": done.draw_pile, "discard": done.discard_pile,
                "energy": done.energy, "rng_state": done.rng.state}})
    return {"schema_version": 1, "reference": reference + "; actual PlayCard and draw-result continuation; official Block cap correction", "cases": cases}


def shuffle_fixtures():
    """Actual explicit draw shuffle, including empty/singleton events and repeated RNG use."""
    from itertools import product
    from spire_rl.game import Effect, EffectType, Target
    from spire_rl.game.engine import _resolve
    cases = []
    for draw, seed, repeats, blocked in product(((), ("a",), ("a", "b"), ("c", "a", "b"), ("e", "a", "c", "b", "d")), (0, 42, -1), (1, 2), (False, True)):
        cards = {key: CardDefinition(key, 0, ()) for key in (*draw, "held", "old")}
        state = new_game(deck=(), cards=cards, enemy_hp=100, enemy_attack=0)
        state.hand, state.draw_pile, state.discard_pile = ["held"], list(draw), ["old"]
        state.rng, state.no_draw = RNG(seed), blocked
        for _ in range(repeats):
            _resolve(state, Effect(EffectType.SHUFFLE_DRAW_PILE, 0, Target.SELF))
        cases.append({"draw": draw, "seed": seed, "repeats": repeats, "blocked": blocked,
            "after": {"draw": state.draw_pile, "hand": state.hand, "discard": state.discard_pile, "rng_state": state.rng.state}})
    return {"schema_version": 1, "reference": "actual SHUFFLE_DRAW_PILE and _shuffle_draw_pile; no pending search or callbacks", "cases": cases}


if __name__ == "__main__":
    import argparse
    import importlib
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--card", help="actual zero-cost draw-result card module, including upgrade")
    source.add_argument("--branch", action="store_true", help="generic Skill-Block probe")
    source.add_argument("--shuffle", action="store_true", help="explicit draw-pile shuffle")
    args = parser.parse_args()
    if args.card:
        module = importlib.import_module(f"spire_rl.game.content.board_game.cards.{args.card}")
        data = branch_fixtures((module.CARD, module.UPGRADED), reference=f"actual cards.{args.card} base and upgrade")
        name = args.card
    elif args.shuffle:
        data, name = shuffle_fixtures(), "shuffle"
    else:
        data, name = (branch_fixtures(), "draw_branch") if args.branch else (fixtures(), "draw")
    destination = Path(__file__).resolve().parents[1] / f"elixir/test/fixtures/{name}.json"
    destination.write_text(json.dumps(data, separators=(",", ":")) + "\n")
