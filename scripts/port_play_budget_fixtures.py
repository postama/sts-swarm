"""Python play countdown, zero presence, and reapplication through actual legal plays."""
import itertools
import json
from pathlib import Path
from spire_rl.game import CardDefinition, CardKind, Effect, EffectType, PlayCard, PowerDefinition, Target, legal_actions, new_game, step
from spire_rl.game.engine import _resolve
from spire_rl.game.rng import RNG


def snapshot(state, key="budget"):
    return {"remaining": state.power_stacks.get(key, 0),
            "present": key in state.player_power_definitions,
            "legal": [state.hand[a.hand_index] for a in legal_actions(state) if isinstance(a, PlayCard)],
            "hand": state.hand, "discard": state.discard_pile, "block": state.block,
            "cards": state.cards_played_this_turn, "energy": state.energy, "rng_state": state.rng.state}


def fixtures(power=None):
    power = power or PowerDefinition("budget", (), card_play_budget=True, replace_stacks_on_apply=True)
    cards = {f"c{i}": CardDefinition(f"c{i}", 0, (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),), card_kind=CardKind.SKILL) for i in range(6)}
    cases = []
    for initial, reapply, seed in itertools.product((1, 2, 5), (None, 0, 1, 4), (0, 42)):
        state = new_game(deck=(), cards=cards, enemy_hp=40, enemy_attack=0)
        state.hand, state.rng = list(cards), RNG(seed)
        _resolve(state, Effect(EffectType.APPLY_POWER, initial, Target.SELF, power=power))
        steps = []
        for index in range(6):
            if index == 2 and reapply is not None:
                _resolve(state, Effect(EffectType.APPLY_POWER, reapply, Target.SELF, power=power))
            before = snapshot(state, power.key)
            played = PlayCard(0) in legal_actions(state)
            if played:
                state = step(state, PlayCard(0))
            steps.append({"played": played, "before": before, "after": snapshot(state, power.key)})
        cases.append({"initial": initial, "reapply": reapply, "seed": seed, "steps": steps})
    return {"schema_version": 1, "classification": "python_play_budget_parity",
            "reference": "PowerDefinition.card_play_budget; actual APPLY_POWER, legal_actions and PlayCard", "cases": cases}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/play_budget.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
