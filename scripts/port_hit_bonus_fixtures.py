"""Python's Simmering Fury modifier applied to generic two-hit cards."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Stance, Target, new_game, step
from spire_rl.game.content.board_game.powers.simmering_fury import POWER
from spire_rl.game.engine import _resolve
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    hit = Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY)
    card = CardDefinition("two-hit", 1, (hit, hit))
    for stacks, stance, modifiers, block, seed in product((0, 1, 2, 3), Stance,
        ((0, 0, 0), (8, 0, 1), (2, 1, 1), (0, 1, 0)), (0, 3), (0, 42)):
        state = new_game(deck=(), cards={card.key: card}, player_hp=10, enemy_hp=100, enemy_attack=0)
        state.hand, state.stance, state.rng = [card.key], stance, RNG(seed)
        state.player_strength, state.player_weak, state.enemy_vulnerable = modifiers
        state.enemy_block = block
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=POWER))
        after = step(state, PlayCard(0))
        cases.append({"stacks": stacks, "stance": stance.name.lower(), "strength": modifiers[0],
                      "weak": modifiers[1], "vulnerable": modifiers[2], "block": block, "seed": seed,
                      "after": {"hp": after.enemy_hp, "block": after.enemy_block,
                                "vulnerable": after.enemy_vulnerable, "weak": after.player_weak,
                                "energy": after.energy, "hand": after.hand, "discard": after.discard_pile,
                                "rng_state": after.rng.state}})
    return {"schema_version": 1, "reference": "Simmering Fury's wrath_normal_damage_bonus_per_stack; generic step/PlayCard",
            "classification": "python_passive_hit_bonus_parity", "cases": cases}


def scoped_card_fixtures(power_definition=None, *, stack_values=(0, 1, 3)):
    """Shared actual tag-filtered damage/Block bonuses, including non-starter Strikes."""
    from spire_rl.game import CardKind, CardTag, PowerDefinition
    power = power_definition or PowerDefinition("scoped-probe", (
        Effect(EffectType.GAIN_CARD_DAMAGE_BONUS, 1, Target.SELF, required_card_tag=CardTag.STARTER_STRIKE),
        Effect(EffectType.GAIN_CARD_BLOCK_BONUS, 1, Target.SELF, required_card_tag=CardTag.STARTER_DEFEND),
    ))
    profiles = (("attack", "starter_strike", True), ("attack", None, False),
                ("attack", None, True), ("skill", "starter_defend", False), ("skill", None, False))
    cases = []
    for stacks, profile, modifiers, player_block, enemy_block, dexterity, seed in product(
        stack_values, profiles, ((0, 0, 0), (2, 0, 1), (2, 1, 1), (0, 1, 0)),
        (0, 19), (0, 3), (0, 2), (0, 42)
    ):
        kind, tag, contains_strike = profile
        key = "probe Strike" if contains_strike and tag is None else "probe"
        tags = (getattr(CardTag, tag.upper()),) if tag else ()
        effect = Effect(EffectType.DEAL_DAMAGE if kind == "attack" else EffectType.GAIN_BLOCK,
                        1, Target.ENEMY if kind == "attack" else Target.SELF)
        card = CardDefinition(key, 0, (effect, effect),
                              card_kind=CardKind.ATTACK if kind == "attack" else CardKind.SKILL,
                              tags=tags)
        state = new_game(deck=(), cards={key: card}, player_hp=10, enemy_hp=100, enemy_attack=0)
        state.hand, state.energy, state.block = [key], 0, player_block
        state.player_strength, state.player_weak, state.enemy_vulnerable = modifiers
        state.enemy_block, state.player_dexterity, state.rng = enemy_block, dexterity, RNG(seed)
        if stacks:
            _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=power))
        after = step(state, PlayCard(0))
        cases.append({"key": key, "stacks": stacks, "kind": kind, "tag": tag, "contains_strike": contains_strike,
            "strength": modifiers[0], "weak": modifiers[1], "vulnerable": modifiers[2],
            "block": player_block, "enemy_block": enemy_block, "dexterity": dexterity, "seed": seed,
            "after": {"hp": after.enemy_hp, "enemy_block": after.enemy_block,
                "weak": after.player_weak, "vulnerable": after.enemy_vulnerable,
                "block": min(20, after.block), "python_block": after.block,
                "discard": after.discard_pile, "energy": after.energy, "rng_state": after.rng.state}})
    return {"schema_version": 1, "reference": f"actual {power.key} stack effects; generic two-effect PlayCard; official Block cap correction", "cases": cases}


if __name__ == "__main__":
    import argparse
    import importlib
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--scoped", action="store_true")
    source.add_argument("--power", help="actual card-bonus Power module")
    args = parser.parse_args()
    if args.power:
        power = importlib.import_module(f"spire_rl.game.content.board_game.powers.{args.power}").POWER
        data, name = scoped_card_fixtures(power, stack_values=(1, 3)), args.power + "_power"
    elif args.scoped:
        data, name = scoped_card_fixtures(), "scoped_card_bonuses"
    else:
        data, name = fixtures(), "hit_bonuses"
    destination = Path(__file__).resolve().parents[1] / f"elixir/test/fixtures/{name}.json"
    destination.write_text(json.dumps(data, separators=(",", ":")) + "\n")
