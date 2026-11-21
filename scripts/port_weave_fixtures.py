"""Actual Weave Scry replacements with paired physical-copy aliases and all subset choices."""
import itertools
import json
from dataclasses import replace
from pathlib import Path

from spire_rl.game import CardDefinition, ChooseEnemyTarget, ChooseScryDiscards, EnemyDefinition, PlayCard, Stance, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.weave import CARD, UPGRADED
from spire_rl.game.content.board_game.cards.third_eye import CARD as THIRD_EYE
from spire_rl.game.content.board_game.cards.cut_through_fate import CARD as CUT
from spire_rl.game.rng import RNG


def snapshot(state):
    enemies = []
    for i, member in enumerate(state.enemy_members):
        active = i == state.active_enemy_index
        enemies.append({"hp": state.enemy_hp if active else member.hp,
                        "block": state.enemy_block if active else member.block,
                        "vulnerable": state.enemy_vulnerable if active else member.vulnerable})
    return {"hand": state.hand, "draw": state.draw_pile, "discard": state.discard_pile,
            "enemies": enemies, "energy": state.energy, "block": min(20, state.block),
            "weak": state.player_weak, "cards": state.cards_played_this_turn,
            "attacks": state.attacks_played_this_turn, "rng_state": state.rng.state}


def fixtures():
    cases = []
    for card, stance, mods, block, seed in itertools.product(
        (CARD, UPGRADED), Stance, ((0, 0, 0), (8, 0, 1), (2, 1, 1), (0, 1, 0)), (0, 3), (0, 42)
    ):
        cards = {key: CardDefinition(key, 0, ()) for key in ("held", "filler")}
        cards.update({"w1": replace(card, key="w1", upgrade=None), "w2": replace(card, key="w2", upgrade=None), THIRD_EYE.key: THIRD_EYE})
        state = new_game(deck=(), cards=cards, player_hp=10,
                         enemies=(EnemyDefinition("e0", 100, 0),))
        state.hand, state.draw_pile, state.energy = [THIRD_EYE.key, "held"], ["filler", "w2", "w1"], 1
        state.stance, state.rng = stance, RNG(seed)
        state.player_strength, state.player_weak, state.enemy_vulnerable = mods
        state.enemy_block = block
        waiting = step(state, PlayCard(0))
        actions = [a for a in legal_actions(waiting) if isinstance(a, ChooseScryDiscards)]
        cases.append({"key": card.key, "stance": stance.name.lower(), "strength": mods[0], "weak": mods[1],
                      "vulnerable": mods[2], "enemy_block": block, "seed": seed,
                      "results": [{"selected": [waiting.pending_scry_cards[i] for i in a.revealed_indices],
                                   "after": snapshot(step(waiting, a))} for a in actions]})
    targets = []
    for card, seed in itertools.product((CARD, UPGRADED), (0, 42)):
        cards = {"w1": replace(card, key="w1", upgrade=None), "filler": CardDefinition("filler", 0, ()), CUT.key: CUT}
        state = new_game(deck=(), cards=cards, player_hp=10,
                         enemies=(EnemyDefinition("e0", 100, 0), EnemyDefinition("e1", 100, 0)))
        state.hand, state.draw_pile, state.energy, state.rng = [CUT.key], ["filler", "w1"], 1, RNG(seed)
        looking = step(state, PlayCard(0, enemy_index=0))
        choosing = step(looking, ChooseScryDiscards((0,)))
        actions = [a for a in legal_actions(choosing) if isinstance(a, ChooseEnemyTarget)]
        targets.append({"key": card.key, "seed": seed, "targets": [a.enemy_index for a in actions],
                        "results": [{"target": a.enemy_index, "after": snapshot(step(choosing, a))} for a in actions]})
    return {"schema_version": 1, "classification": "python_catalog_parity_for_supported_nonterminal_interactions",
            "reference": "actual cards.weave with Third Eye and Cut Through Fate plays and Scry/target actions",
            "copy_setup": "w1/w2 are mechanically identical Python key aliases for distinct Elixir physical copies",
            "cases": cases, "target_cases": targets}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/weave_scry.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
