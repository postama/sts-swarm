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


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/flex.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
