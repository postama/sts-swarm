"""Actual Flex sequences through attacks, later permanent gain and end-turn expiration."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import Effect, EffectType, EndTurn, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.cards.flex import CARD, UPGRADED
from spire_rl.game.content.board_game.cards.twin_strike import CARD as TWIN
from spire_rl.game.engine import _resolve


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for strength, copies, attacks, permanent in product((0, 7, 8), (1, 2), (0, 1, 2), (0, 2)):
            state = new_game(deck=(), cards={card.key: card, TWIN.key: TWIN}, enemy_hp=100, enemy_attack=0, hand_size=1)
            state.hand, state.energy, state.player_strength = [card.key] * copies + [TWIN.key] * attacks, attacks, strength
            for _ in range(copies + attacks):
                state = step(state, PlayCard(0))
            _resolve(state, Effect(EffectType.GAIN_STRENGTH, permanent, Target.SELF))
            before = {"strength": state.player_strength, "temporary": state.temporary_strength,
                      "enemy_hp": state.enemy_hp, "energy": state.energy,
                      "discard": list(state.discard_pile), "exhaust": list(state.exhaust_pile)}
            after = step(state, EndTurn())
            cases.append({"key": card.key, "strength": strength, "copies": copies, "attacks": attacks,
                          "permanent": permanent, "before_expiration": before,
                          "after_strength": after.player_strength, "after_temporary": after.temporary_strength})
    return {"schema_version": 1, "reference": "cards.flex/Twin Strike; PlayCard, shared gain resolver, EndTurn",
            "comparison_scope": "printed plays and Strength expiration; not complete EndTurn replay parity", "cases": cases}


def chosen_x_temporary_fixtures(card_definitions, *, reference):
    """Actual chosen-X temporary gain, with raw expiry beside literal lose-X text."""
    from spire_rl.game import legal_actions
    from spire_rl.game.rng import RNG
    cases = []
    for card, strength, energy, permanent, seed in product(card_definitions, (0, 7, 8), (0, 3, 6), (0, 2), (0, 42)):
        state = new_game(deck=(), cards={card.key: card}, player_hp=10, enemy_hp=100, enemy_attack=0)
        state.hand, state.energy, state.player_strength, state.rng = [card.key], energy, strength, RNG(seed)
        outcomes = []
        for action in legal_actions(state):
            if not isinstance(action, PlayCard): continue
            played = step(state, action)
            _resolve(played, Effect(EffectType.GAIN_STRENGTH, permanent, Target.SELF))
            before = {"strength": played.player_strength, "energy": played.energy,
                "discard": list(played.discard_pile), "exhaust": list(played.exhaust_pile), "rng_state": played.rng.state}
            after = step(played, EndTurn())
            expected = max(0, before["strength"] - action.x_energy)
            outcomes.append({"x_energy": action.x_energy, "before_expiry": before,
                "python_after_strength": after.player_strength, "after_strength": expected,
                "classification": "printed_lose_x_cap_correction" if expected != after.player_strength else "python_parity"})
        cases.append({"key": card.key, "strength": strength, "energy": energy, "permanent": permanent,
                      "seed": seed, "outcomes": outcomes})
    return {"schema_version": 1, "reference": reference + "; actual PlayCard/EndTurn; final Strength only after end-turn",
            "correction": "imported lose-X text expires chosen X, including Strength not gained at the cap", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/flex.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
