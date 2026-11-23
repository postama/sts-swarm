"""Hit-group evidence from Python card plays and enemy turns, plus printed-rule corrections."""
import json
from pathlib import Path

from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, EnemyDefinition,
                           PlayCard, Target, new_game, step)
from spire_rl.game.definitions import EnemyMove
from spire_rl.game.engine import _take_enemy_turn


def fixtures():
    cases = []
    for source in ("player", "enemy"):
        for strength in (0, 2):
            for weak in (0, 1, 3):
                for vulnerable in (0, 1, 3):
                    for base in (0, 2):
                        for hits in (1, 3):
                            for block in (0, 2):
                                if source == "player":
                                    card = CardDefinition("hit-fixture", 0, tuple(
                                        Effect(EffectType.DEAL_DAMAGE, base, Target.ENEMY) for _ in range(hits)),
                                        card_kind=CardKind.ATTACK)
                                    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1,
                                                     player_hp=100, player_max_hp=100, enemy_hp=100, enemy_attack=0)
                                    state.player_strength, state.player_weak = strength, weak
                                    state.enemy_vulnerable, state.enemy_block = vulnerable, block
                                    result = step(state, PlayCard(0))
                                    observed = {"hp": result.enemy_hp, "block": result.enemy_block,
                                                "weak": result.player_weak, "vulnerable": result.enemy_vulnerable}
                                else:
                                    enemy = EnemyDefinition("hit-fixture", 100, 0, moves=(EnemyMove("hit", (1, 2, 3, 4, 5, 6), tuple(
                                        Effect(EffectType.DEAL_DAMAGE, base, Target.PLAYER) for _ in range(hits))),))
                                    state = new_game(enemy=enemy, player_hp=100, player_max_hp=100)
                                    state.enemy_strength, state.enemy_weak = strength, weak
                                    state.player_vulnerable, state.block = vulnerable, block
                                    _take_enemy_turn(state)
                                    observed = {"hp": state.player_hp, "block": state.block,
                                                "weak": state.enemy_weak, "vulnerable": state.player_vulnerable}
                                damage = base + strength
                                if weak and not vulnerable:
                                    damage = max(0, damage - 1)
                                elif vulnerable and not weak:
                                    damage *= 2
                                expected = {"hp": 100 - max(0, hits * damage - block),
                                            "block": max(0, block - hits * damage),
                                            "weak": max(0, weak - 1), "vulnerable": max(0, vulnerable - 1)}
                                cases.append({"source": source, "strength": strength, "weak": weak,
                                              "vulnerable": vulnerable, "base": base, "hits": hits,
                                              "block": block, "python": observed, "expected": expected,
                                              "classification": "python_parity" if observed == expected else "official_rule_correction"})
    return {"schema_version": 1, "reference": "Python card step / enemy turn; rulebook v2.30 pp.14,24", "cases": cases}


def defeat_bonus_fixtures(card_definitions=None, *, exclude_minions=True):
    """Actual card hits and their previous-damage-kill reward, with explicit minion input."""
    from itertools import product
    from dataclasses import replace
    from spire_rl.game import PowerDefinition
    from spire_rl.game.rng import RNG
    cards = card_definitions or (CardDefinition("probe", 1, (
        Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),
        Effect(EffectType.GAIN_STRENGTH, 1, Target.SELF, requires_previous_damage_kill=True, excludes_minion=True),
    ), card_kind=CardKind.ATTACK, exhaust=True),)
    minion_power = PowerDefinition("minion-input", (), is_minion=True)
    cases = []
    for card, hp, block, strength, weak, vulnerable, minion, spare, seed in product(
        cards, (1, 3, 4, 7), (0, 2), (0, 2, 7), (0, 1), (0, 1), (False, True), (False, True), (0, 42)
    ):
        enemies = tuple(EnemyDefinition(f"e{i}", 100, 0) for i in range(2 if spare else 1))
        state = new_game(deck=(), cards={card.key: card}, enemies=enemies, player_hp=10)
        state.hand, state.energy, state.rng = [card.key], 3, RNG(seed)
        state.player_strength, state.player_weak = strength, weak
        state.enemy_hp, state.enemy_block, state.enemy_vulnerable, state.enemy_weak = hp, block, vulnerable, 1
        if minion:
            state.enemy_power_definitions[minion_power.key] = minion_power
            state.enemy_power_stacks[minion_power.key] = 1
        after = step(state, PlayCard(0))
        raw = {"hp": after.enemy_hp, "block": after.enemy_block, "vulnerable": after.enemy_vulnerable,
            "enemy_weak": after.enemy_weak, "strength": after.player_strength, "weak": after.player_weak,
            "energy": after.energy, "hand": after.hand, "discard": after.discard_pile,
            "exhaust": after.exhaust_pile, "won": after.winner == "player", "rng_state": after.rng.state}
        expected = dict(raw)
        if not exclude_minions:
            # The user clarified that Feed rewards kills of summoned enemies.
            # Keep raw source state; run the same actual engine transition with
            # only the contradicting exclusion removed, rather than add a reward arithmetically.
            corrected_card = replace(card, effects=tuple(replace(effect, excludes_minion=False) for effect in card.effects))
            corrected = state.clone()
            corrected.cards[card.key] = corrected_card
            corrected = step(corrected, PlayCard(0))
            expected["strength"] = corrected.player_strength
        if after.enemy_hp == 0:
            expected.update(block=0, vulnerable=0, enemy_weak=0)
        cases.append({"key": card.key, "hp": hp, "block": block, "strength": strength, "weak": weak,
            "vulnerable": vulnerable, "minion": minion, "eligible": not (minion and exclude_minions), "spare": spare, "seed": seed,
            "python_after": raw, "after": expected})
    return {"schema_version": 1, "reference": "actual PlayCard, previous-damage-kill and is_minion; ordinary enemies only, no Monster phase systems; official defeat-token cleanup",
        "qualification": "Generic probe preserves source eligibility; actual Feed rewards summoned enemies per user clarification, with raw source retained", "cases": cases}


if __name__ == "__main__":
    import argparse
    import importlib
    parser = argparse.ArgumentParser()
    parser.add_argument("--defeat-bonus", action="store_true")
    parser.add_argument("--card", choices=("feed",))
    args = parser.parse_args()
    if args.card:
        module = importlib.import_module(f"spire_rl.game.content.board_game.cards.{args.card}")
        data, name = defeat_bonus_fixtures((module.CARD, module.UPGRADED), exclude_minions=False), args.card
    else:
        data, name = (defeat_bonus_fixtures(), "defeat_bonuses") if args.defeat_bonus else (fixtures(), "hits")
    destination = Path(__file__).resolve().parents[1] / f"elixir/test/fixtures/{name}.json"
    destination.write_text(json.dumps(data, separators=(",", ":")) + "\n")
