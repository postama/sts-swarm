"""Actual Envenom callbacks supply reference hit-recipient and deferred-liveness evidence."""
import itertools
import json
from pathlib import Path
from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.powers.envenom import POWER
from spire_rl.game.definitions import EnemyDefinition
from spire_rl.game.engine import _resolve
from spire_rl.game.rng import RNG
from scripts.port_poison_fixtures import snapshot


def fixtures():
    cases = []
    for area, damage, hp, block, stacks, seed in itertools.product(
        (False, True), (0, 2), (1, 5), (0, 3), (1, 2), (0, 42)
    ):
        target = Target.ALL_ENEMIES if area else Target.ENEMY
        card = CardDefinition("probe", 1, (Effect(EffectType.DEAL_DAMAGE, damage, target),) * 2)
        enemies = tuple(EnemyDefinition(f"e{i}", hp, 0) for i in range(2))
        state = new_game(deck=(), cards={"probe": card}, enemies=enemies)
        for member in state.enemy_members:
            member.block = block
        state.enemy_block = block
        state.hand, state.energy, state.rng = ["probe"], 1, RNG(seed)
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=POWER))
        after = step(state, PlayCard(0))
        cases.append({"area": area, "damage": damage, "hp": hp, "block": block,
                      "stacks": stacks, "seed": seed,
                      "after": {**snapshot(after), "discard": after.discard_pile}})
    return {"schema_version": 1, "reference": "actual Envenom POWER callbacks during generic two-hit cards",
            "classification": "python_hit_recipient_and_deferred_liveness_resources_not_named_card_verification", "cases": cases}


def optional_other_fixtures(card_definitions=None, *, reference="generic optional second-target Attack"):
    """Actual full legal primary/optional-other target pairs, using one shared hit group."""
    from spire_rl.game import legal_actions
    from scripts.port_conclude_fixtures import snapshot as ordinary_snapshot
    if card_definitions is None:
        card_definitions = (CardDefinition("probe", 2, (
            Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),
            Effect(EffectType.DEAL_DAMAGE, 3, Target.OTHER_ENEMY),
        )),)
    cases = []
    for card, count, hp, modifiers, seed in itertools.product(
        card_definitions, (1, 2, 3), (2, 40),
        ((0, 0), (2, 1), (8, 0)), (0, 42)
    ):
        state = new_game(deck=(), cards={card.key: card}, player_hp=10,
            enemies=tuple(EnemyDefinition(f"e{i}", 40, 0) for i in range(count)))
        state.hand, state.energy, state.player_strength, state.player_weak, state.rng = [card.key], 2, *modifiers, RNG(seed)
        state.enemy_hp = hp
        for i, enemy in enumerate(state.enemy_members):
            enemy.hp, enemy.block, enemy.vulnerable = hp, i % 2, 1 if i != 1 else 0
        state.enemy_block, state.enemy_vulnerable = 0, 1
        results = []
        for action in legal_actions(state):
            if not isinstance(action, PlayCard): continue
            done = step(state, action)
            after = ordinary_snapshot(done)
            after["python_enemies"] = [dict(e) for e in after["enemies"]]
            for enemy in after["enemies"]:
                if enemy["hp"] == 0:
                    enemy["block"], enemy["weak"], enemy["vulnerable"] = 0, 0, 0
            results.append({"target": action.enemy_index, "other": action.other_enemy_index, "after": after})
        cases.append({"key": card.key, "count": count, "hp": hp, "strength": modifiers[0],
                      "weak": modifiers[1], "seed": seed, "results": results})
    return {"schema_version": 1, "reference": reference + "; actual legal_actions/PlayCard target pairs; official defeated-token cleanup correction", "cases": cases}


def selected_hit_fixtures(card_definitions=None, *, reference="generic separately chosen multi-hit Attacks"):
    """Actual per-hit decisions and snapshots, including death and switching back."""
    from spire_rl.game import ChooseEnemyTarget, Stance, legal_actions
    from scripts.port_conclude_fixtures import snapshot as ordinary_snapshot
    if card_definitions is None:
        first = Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY)
        followup = Effect(EffectType.DEAL_DAMAGE, 1, Target.CHOSEN_ENEMY)
        card_definitions = tuple(CardDefinition(f"probe-{n}", 3, (first,) + (followup,) * (n - 1)) for n in (2, 3))
    cases = []
    for card, hp, modifiers, stance, seed, strategy in itertools.product(
        card_definitions, (2, 40), ((0, 0), (2, 0), (0, 2), (2, 2)),
        (Stance.NEUTRAL, Stance.WRATH), (0, 42), ((0,), (0, 1, 0, 2), (2, 1, 0))
    ):
        state = new_game(deck=(), cards={card.key: card}, player_hp=10,
            enemies=tuple(EnemyDefinition(f"e{i}", 40, 0) for i in range(3)))
        state.hand, state.energy, state.player_strength, state.player_weak, state.rng = [card.key], 3, *modifiers, RNG(seed)
        state.stance, state.enemy_hp, state.enemy_block, state.enemy_vulnerable = stance, hp, 0, 1
        for i, enemy in enumerate(state.enemy_members):
            enemy.hp, enemy.block, enemy.vulnerable = hp, (0, 3, 1)[i], (1, 0, 2)[i]
        def snapshot(s):
            after = ordinary_snapshot(s)
            targets = [a.enemy_index for a in legal_actions(s) if isinstance(a, ChooseEnemyTarget)]
            after["targets"] = targets
            after["python_discard"] = list(after["discard"])
            # Printed text, including every remaining hit, precedes cleanup.
            if targets: after["discard"] = [k for k in after["discard"] if k != card.key]
            after["python_enemies"] = [dict(e) for e in after["enemies"]]
            for enemy in after["enemies"]:
                if enemy["hp"] == 0:
                    enemy["block"], enemy["weak"], enemy["vulnerable"] = 0, 0, 0
            return after
        first_target = strategy[0]
        state = step(state, PlayCard(0, enemy_index=first_target))
        initial = snapshot(state)
        steps = []
        index = 1
        while choices := [a for a in legal_actions(state) if isinstance(a, ChooseEnemyTarget)]:
            desired = strategy[index % len(strategy)]
            action = next((a for a in choices if a.enemy_index == desired), choices[0])
            state = step(state, action)
            steps.append({"target": action.enemy_index, "after": snapshot(state)})
            index += 1
        cases.append({"key": card.key, "hits": len(card.effects), "hp": hp, "strength": modifiers[0],
            "weak": modifiers[1], "stance": stance.name.lower(), "seed": seed,
            "first_target": first_target, "initial": initial, "steps": steps})
    return {"schema_version": 1, "reference": reference + "; actual PlayCard/ChooseEnemyTarget after every hit; official cleanup corrections retained beside raw source", "cases": cases}


if __name__ == "__main__":
    import argparse
    import importlib
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--optional-other", action="store_true")
    source.add_argument("--card", help="actual optional-other-target Attack module")
    source.add_argument("--selected-hits", action="store_true")
    source.add_argument("--selected-card", help="actual separately selected multi-hit Attack module")
    args = parser.parse_args()
    if args.selected_card:
        module = importlib.import_module(f"spire_rl.game.content.board_game.cards.{args.selected_card}")
        data = selected_hit_fixtures((module.CARD, module.UPGRADED), reference=f"actual cards.{args.selected_card} base and upgrade")
        name = args.selected_card
    elif args.selected_hits:
        data, name = selected_hit_fixtures(), "selected_hits"
    elif args.card:
        module = importlib.import_module(f"spire_rl.game.content.board_game.cards.{args.card}")
        data = optional_other_fixtures((module.CARD, module.UPGRADED), reference=f"actual cards.{args.card} base and upgrade")
        name = args.card
    elif args.optional_other:
        data, name = optional_other_fixtures(), "optional_other"
    else:
        data, name = fixtures(), "hit_target_trigger"
    path = Path(__file__).resolve().parents[1] / f"elixir/test/fixtures/{name}.json"
    path.write_text(json.dumps(data, separators=(",", ":")) + "\n")
