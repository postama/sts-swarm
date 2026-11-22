"""Shared actual hit/discard plays; preserve raw Python cleanup beside correction."""
import json
from itertools import product
from pathlib import Path

from spire_rl.game import CardDefinition, DiscardCard, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.dagger_throw import CARD, UPGRADED
from spire_rl.game.rng import RNG


def area_discard_fixtures(card_definitions, *, reference):
    """Exercise any chosen-row hit followed by one mandatory chosen discard."""
    from spire_rl.game import ChooseEnemyTarget, EnemyDefinition
    from scripts.port_conclude_fixtures import snapshot

    cases = []
    enemies = tuple(EnemyDefinition(f"e{i}", 40, 0) for i in range(4))
    for card, held, modifiers, block, hp, seed in product(
        card_definitions, ((), ("a",), ("a", "b")),
        ((0, 0, 0), (2, 1, 1), (8, 0, 1)), (0, 3), (1, 40), (0, 42)
    ):
        cards = {key: CardDefinition(key, 0, ()) for key in ("a", "b", "old")}
        cards[card.key] = card
        state = new_game(deck=(), cards=cards, enemies=enemies,
                         enemy_rows=(0, 0, 1, 1), boss_enemy_index=3, player_hp=10)
        state.hand, state.discard_pile, state.energy = [card.key, *held], ["old"], 1
        state.player_strength, state.player_weak, vulnerable = modifiers
        state.enemy_hp, state.enemy_block, state.enemy_vulnerable = hp, block, vulnerable
        for member in state.enemy_members:
            member.hp, member.block, member.vulnerable = hp, block, vulnerable
        state.rng = RNG(seed)
        waiting = step(state, PlayCard(0))
        rows = []
        for row in (a for a in legal_actions(waiting) if isinstance(a, ChooseEnemyTarget)):
            hit = step(waiting, row)
            discards = [a for a in legal_actions(hit) if isinstance(a, DiscardCard)]
            results = []
            for action in discards or [None]:
                done = step(hit, action) if action is not None else hit
                after = snapshot(done)
                after["python_discard"] = list(after["discard"])
                # The played card remains outside discard until all printed text finishes.
                after["discard"] = [k for k in after["discard"] if k != card.key] + [card.key]
                after["manual_discards"] = done.cards_discarded_this_turn
                for enemy in after["enemies"]:
                    if enemy["hp"] == 0:
                        enemy["vulnerable"], enemy["weak"] = 0, 0
                results.append({"selected": [hit.hand[action.hand_index]] if action is not None else None,
                                "after": after})
            rows.append({"target": row.enemy_index, "results": results})
        cases.append({"key": card.key, "held": list(held), "strength": modifiers[0],
                      "weak": modifiers[1], "vulnerable": vulnerable, "block": block,
                      "hp": hp, "seed": seed, "rows": rows})
    return {"schema_version": 1, "reference": reference,
            "corrections": ["printed discard before played-card cleanup", "defeat token cleanup"],
            "cases": cases}


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for modifiers, block, draw_count, blocked, seed in product(
            ((0, 0, 0), (2, 0, 0), (1, 1, 1)), (0, 3), (0, 1), (False, True), (0, 42)
        ):
            strength, weak, vulnerable = modifiers
            draw = ["draw"] if draw_count else []
            cards = {key: CardDefinition(key, 0, ()) for key in ("old", "draw", "a", "b")}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, enemy_hp=30, enemy_attack=0)
            state.hand, state.draw_pile, state.discard_pile = [card.key, "old"], draw, ["a", "b"]
            state.energy, state.no_draw, state.rng = 1, blocked, RNG(seed)
            state.player_strength, state.player_weak = strength, weak
            state.enemy_vulnerable, state.enemy_block = vulnerable, block
            played = step(state, PlayCard(0))
            results = []
            for action in legal_actions(played):
                if not isinstance(action, DiscardCard):
                    continue
                selected = [played.hand[action.hand_index]]
                after = step(played, action)
                corrected = list(after.discard_pile)
                corrected.remove(card.key)
                corrected.append(card.key)
                results.append({"selected": selected, "hand": after.hand, "draw": after.draw_pile,
                                "python_discard": after.discard_pile, "discard": corrected,
                                "energy": after.energy, "hp": after.enemy_hp, "block": after.enemy_block,
                                "weak": after.player_weak, "vulnerable": after.enemy_vulnerable,
                                "rng_state": after.rng.state, "manual_discards": after.cards_discarded_this_turn})
            cases.append({"key": card.key, "strength": strength, "weak": weak, "vulnerable": vulnerable,
                          "block": block, "draw": draw, "blocked": blocked, "seed": seed, "results": results})
    return {"schema_version": 1, "reference": "cards.dagger_throw; PlayCard/DiscardCard",
            "correction": "printed discard before played-card cleanup", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/dagger_throw.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
