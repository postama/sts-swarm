"""Python surrogate attack arithmetic/counters, plus explicit non-card trigger correction."""
import itertools
import json
from pathlib import Path
from spire_rl.game import CardDefinition, Effect, EffectType, RelicDefinition, Stance, Target, Trigger, TriggeredEffect, new_game
from spire_rl.game.content.board_game.cards.shiv_surrogate import CARD, UPGRADED
from spire_rl.game.engine import _play_virtual_attack
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    for card, stance, strength, weak, vulnerable, block, seed in itertools.product(
        (CARD, UPGRADED), Stance, (0, 2), (0, 1), (0, 1), (0, 3), (0, 42)
    ):
        cards = {"held": CardDefinition("held", 0, ()), "old": CardDefinition("old", 0, ())}
        state = new_game(deck=(), cards=cards, player_hp=10, enemy_hp=100, enemy_attack=0)
        state.hand, state.discard_pile = ["held"], ["old"]
        state.energy, state.stance, state.rng = 0, stance, RNG(seed)
        state.player_strength, state.player_weak, state.enemy_vulnerable, state.enemy_block = strength, weak, vulnerable, block
        state.cards_played_this_turn, state.attacks_played_this_turn = 2, 1
        _play_virtual_attack(state, card, count_for_card_play_budget=False)
        cases.append({"history": [{"key": c.key, "cost": c.cost, "copyable": c.copyable, "copyable_by_history": c.copyable_by_history} for c in state.played_cards_this_turn], "damage": card.effects[0].amount, "stance": stance.name.lower(), "strength": strength,
                      "weak": weak, "vulnerable": vulnerable, "block": block, "seed": seed,
                      "after": {"hp": state.enemy_hp, "block": state.enemy_block,
                                "weak": state.player_weak, "vulnerable": state.enemy_vulnerable,
                                "cards": state.cards_played_this_turn, "attacks": state.attacks_played_this_turn,
                                "energy": state.energy, "hand": state.hand, "discard": state.discard_pile,
                                "rng_state": state.rng.state}})
    relic = RelicDefinition("card-only", (TriggeredEffect(Trigger.CARD_PLAYED, 1.0,
        (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),)),))
    state = new_game(deck=(), cards={}, relics=(relic,), enemy_hp=100, enemy_attack=0)
    _play_virtual_attack(state, CARD, count_for_card_play_budget=False)
    return {"schema_version": 1, "reference": "engine._play_virtual_attack with actual Shiv surrogates",
            "classification": "python_arithmetic_and_count_parity_with_official_non_card_fact_correction",
            "cases": cases, "card_trigger_example": {"python_block": state.block, "official_block": 0}}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/virtual_attack.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
