"""Real Python Shiv gain/use/overflow sequences; normalize its unbounded pool."""
import itertools
import json
from pathlib import Path

from spire_rl.game import CardDefinition, CardKind, Effect, EffectType, PlayCard, Target, legal_actions, new_game, step
from spire_rl.game.actions import DiscardExcessShiv, UseShiv
from spire_rl.game.engine import _resolve
from spire_rl.game.rng import RNG


def snapshot(state):
    return {"stored": min(5, state.shivs), "excess": max(0, state.shivs - 5),
            "can_use": UseShiv(0) in legal_actions(state),
            "can_skip": DiscardExcessShiv() in legal_actions(state),
            "hp": state.enemy_hp, "block": state.enemy_block,
            "weak": state.player_weak, "vulnerable": state.enemy_vulnerable,
            "cards": state.cards_played_this_turn, "attacks": state.attacks_played_this_turn,
            "energy": state.energy, "hand": state.hand, "discard": state.discard_pile,
            "rng_state": state.rng.state}


def fixtures():
    cases = []
    for initial, gain, policy, seed in itertools.product((0, 4, 5), (0, 1, 3, 7), ("use", "skip", "alternate"), (0, 42)):
        cards = {"held": CardDefinition("held", 0, ()), "old": CardDefinition("old", 0, ())}
        state = new_game(deck=(), cards=cards, enemy_hp=100, enemy_attack=0)
        state.hand, state.discard_pile, state.energy = ["held"], ["old"], 0
        state.rng, state.shivs = RNG(seed), initial
        state.player_strength, state.player_weak = 2, 1
        state.enemy_vulnerable, state.enemy_block = 1, 3
        state.cards_played_this_turn, state.attacks_played_this_turn = 2, 1
        _resolve(state, Effect(EffectType.GAIN_SHIV, gain, Target.SELF))
        after_gain = snapshot(state)
        actions = []
        index = 0
        while state.shivs > 5:
            use = policy == "use" or (policy == "alternate" and index % 2 == 0)
            state = step(state, UseShiv(0) if use else DiscardExcessShiv())
            actions.append({"action": "use" if use else "skip", "after": snapshot(state)})
            index += 1
        # Exercise stored-token use after overflow has been settled.
        while state.shivs:
            state = step(state, UseShiv(0))
            actions.append({"action": "use", "after": snapshot(state)})
        cases.append({"initial": initial, "gain": gain, "policy": policy, "seed": seed,
                      "after_gain": after_gain, "steps": actions})
    producer = CardDefinition("producer", 0, (Effect(EffectType.GAIN_SHIV, 3, Target.SELF),
        Effect(EffectType.GAIN_BLOCK, 2, Target.SELF)), card_kind=CardKind.SKILL)
    state = new_game(deck=(), cards={"producer": producer}, enemy_hp=100, enemy_attack=0)
    state.hand, state.shivs = ["producer"], 4
    state = step(state, PlayCard(0))
    return {"schema_version": 1,
            "reference": "engine GAIN_SHIV, legal_actions, UseShiv and DiscardExcessShiv",
            "classification": "normalized_python_token_and_attack_parity",
            "cases": cases,
            "printed_continuation_example": {"python_block": state.block,
                "python_cards": state.cards_played_this_turn, "python_shivs": state.shivs}}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/shivs.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
