"""Shared printed-option final-outcome fixtures, with source timing limits explicit."""
import argparse
import importlib
import itertools
from dataclasses import replace
import json
from pathlib import Path
from spire_rl.game import CardDefinition, CardKind, ChooseCardOption, Effect, EffectType, PlayCard, Target, legal_actions, new_game, step
from spire_rl.game.definitions import EnemyDefinition
from spire_rl.game.engine import _card_effects_need_enemy_choice


def snapshot(state):
    enemies = []
    for i, member in enumerate(state.enemy_members):
        active = i == state.active_enemy_index
        enemies.append({"hp": state.enemy_hp if active else member.hp,
                        "block": state.enemy_block if active else member.block,
                        "weak": state.enemy_weak if active else member.weak,
                        "vulnerable": state.enemy_vulnerable if active else member.vulnerable})
    return {"enemies": enemies, "hp": state.player_hp, "block": min(20, state.block), "python_block": state.block,
            "strength": state.player_strength, "weak": state.player_weak, "energy": state.energy, "miracles": state.miracles,
            "hand": state.hand, "draw": state.draw_pile, "discard": state.discard_pile,
            "exhaust": state.exhaust_pile, "powers": state.active_powers, "rng_state": state.rng.state}


def probe():
    options = (CardDefinition("block-option", 0, (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),), playable=False, card_kind=CardKind.STATUS),
               CardDefinition("energy-option", 0, (Effect(EffectType.GAIN_ENERGY, 2, Target.SELF),), playable=False, card_kind=CardKind.STATUS))
    return (CardDefinition("probe", 1, (Effect(EffectType.CHOOSE_CARD_OPTION, 0, Target.SELF, options=options),), exhaust=True),)


def fixtures(card_definitions=None, *, reference="generic two-option probe", miracles_values=(0,), preserve_attack_modifiers=False):
    card_definitions = probe() if card_definitions is None else card_definitions
    cases = []
    modifier_cases = ((0, 0, 0), (2, 0, 1), (2, 1, 1), (0, 1, 0)) if preserve_attack_modifiers else ((0, 0, 0), (2, 1, 1))
    for card, modifiers, enemy_block, block, energy, miracles in itertools.product(
            card_definitions, modifier_cases, (0, 3), (0, 19), (0, 1, 3), miracles_values):
        cards = {card.key: card, "idle": CardDefinition("idle", 0, ())}
        state = new_game(deck=(), cards=cards, player_hp=10, enemies=(EnemyDefinition("e0", 100, 0), EnemyDefinition("e1", 100, 0)))
        state.hand, state.energy, state.miracles, state.block = [card.key, "idle"], energy, miracles, block
        state.player_strength, state.player_weak, state.enemy_vulnerable = modifiers
        state.enemy_block = enemy_block
        for member in state.enemy_members:
            member.block, member.vulnerable = enemy_block, modifiers[2]
        actions = [a for a in legal_actions(state) if isinstance(a, PlayCard) and a.hand_index == 0]
        plays = []
        for action in actions:
            waiting = step(state, action)
            options = [a for a in legal_actions(waiting) if isinstance(a, ChooseCardOption)]
            outcomes = []
            for choice in options:
                python = snapshot(step(waiting, choice))
                expected = python
                if preserve_attack_modifiers:
                    selected = waiting.pending_card_options[choice.option_index]
                    corrected = state.clone()
                    corrected.cards[card.key] = replace(card, effects=selected.effects)
                    expected = snapshot(step(corrected, action))
                selected = waiting.pending_card_options[choice.option_index]
                capped_miracles = any(effect.type == EffectType.GAIN_MIRACLES for effect in selected.effects)
                if capped_miracles:
                    expected = {**expected, "energy": waiting.energy}
                outcomes.append({"option": choice.option_index, "after": expected, "python_after": python,
                                 "classification": ("official_miracle_cap_correction" if capped_miracles else "single_parent_attack_modifier_correction") if expected != python else "official_block_cap_correction" if expected["python_block"] > 20 else "python_catalog_parity"})
            plays.append({"target": action.enemy_index if _card_effects_need_enemy_choice(card.effects) else None,
                          "options": [choice.option_index for choice in options], "outcomes": outcomes,
                          "after": snapshot(waiting) if not options else None})
        cases.append({"key": card.key, "strength": modifiers[0], "weak": modifiers[1], "vulnerable": modifiers[2],
                      "enemy_block": enemy_block, "block": block, "energy": energy, "miracles": miracles, "plays": plays})
    return {"schema_version": 1, "reference": reference + "; legal_actions, PlayCard and ChooseCardOption",
            "comparison_scope": "final resources/zones/options; parent stays playing until branch completion per rulebook p.12 rather than Python's premature cleanup", "cases": cases}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--card")
    parser.add_argument("--preserve-attack-modifiers", action="store_true")
    parser.add_argument("--miracles", type=int, nargs="+", default=[0])
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    definitions, reference = None, "generic two-option probe"
    if args.card:
        module = importlib.import_module(f"spire_rl.game.content.board_game.cards.{args.card}")
        definitions, reference = (module.CARD, module.UPGRADED), f"actual cards.{args.card}"
    args.output.write_text(json.dumps(fixtures(definitions, reference=reference, miracles_values=tuple(args.miracles), preserve_attack_modifiers=args.preserve_attack_modifiers), separators=(",", ":")) + "\n")
