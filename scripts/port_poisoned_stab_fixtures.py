"""Actual Poisoned Stab hit, token application, Exhaust and Poison callback."""
import itertools
import json
from pathlib import Path
from spire_rl.game import Effect, EffectType, PlayCard, Target, Trigger, new_game, step
from spire_rl.game.content.board_game.cards.poisoned_stab import CARD, UPGRADED
from spire_rl.game.engine import _resolve, _trigger
from spire_rl.game.rng import RNG


def snapshot(state):
    return {"hp": state.enemy_hp, "block": state.enemy_block, "poison": state.enemy_poison,
        "weak": state.player_weak, "vulnerable": state.enemy_vulnerable, "energy": state.energy,
        "cards": state.cards_played_this_turn, "attacks": state.attacks_played_this_turn,
        "hand": state.hand, "discard": state.discard_pile, "exhaust": state.exhaust_pile,
        "rng_state": state.rng.state}


def fixtures():
    cases = []
    for card, strength, weak, vulnerable, block, poison, seed in itertools.product((CARD, UPGRADED), (0, 2), (0, 1), (0, 1), (0, 3), (0, 29, 30), (0, 42)):
        state = new_game(deck=(), cards={card.key: card}, enemy_hp=100, enemy_attack=0)
        state.hand, state.energy, state.rng = [card.key], 1, RNG(seed)
        state.player_strength, state.player_weak, state.enemy_vulnerable, state.enemy_block = strength, weak, vulnerable, block
        _resolve(state, Effect(EffectType.APPLY_POISON, poison, Target.ENEMY))
        state = step(state, PlayCard(0))
        after_play = snapshot(state)
        _trigger(state, Trigger.END_TURN_BEFORE_CARDS)
        cases.append({"key": card.key, "strength": strength, "weak": weak, "vulnerable": vulnerable,
            "block": block, "poison": poison, "seed": seed, "after_play": after_play, "after_proc": snapshot(state)})
    return {"schema_version": 1, "reference": "actual Poisoned Stab CARD/UPGRADED; PlayCard and Poison callback",
        "classification": "python_catalog_and_poison_resource_parity", "cases": cases}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/poisoned_stab.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
