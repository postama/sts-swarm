"""Actual generic Python row/all-enemy card plays, separate from named catalog claims."""
import json
from itertools import product
from pathlib import Path

from spire_rl.game import CardDefinition, CardKind, Effect, EffectType, PlayCard, new_game, step
from spire_rl.game.definitions import EnemyDefinition, Target
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    enemies = tuple(EnemyDefinition(f"e{i}", 20, 0) for i in range(4))
    for kind, rows, boss, dead, scope, modifiers, seed in product(
        ("skill", "attack"), ((0, 0, 1, 1), (0, 1, 2, 3), (2, 2, 0, 1)),
        (None, 3), (None, 1, 2, 3), ("enemy_row", "all_enemies"),
        (0, 1, 2), (0, 42)
    ):
        target = Target.ENEMY_ROW if scope == "enemy_row" else Target.ALL_ENEMIES
        strength, weak, vulnerable = ((0, 0, (0, 2, 3)[modifiers]) if kind == "skill"
                                      else ((0, 0, 0), (2, 1, 1), (8, 0, 1))[modifiers])
        effects = ((Effect(EffectType.APPLY_VULNERABLE, 1, target),) if kind == "skill"
                   else (Effect(EffectType.DEAL_DAMAGE, 2, target),) * 2)
        card = CardDefinition("area", 1, effects,
                              card_kind=CardKind.SKILL if kind == "skill" else CardKind.ATTACK)
        state = new_game(deck=(), cards={"area": card}, player_hp=10,
                         enemies=enemies, enemy_rows=rows, boss_enemy_index=boss)
        state.hand, state.energy = ["area"], 3
        state.player_strength, state.player_weak = strength, weak
        for index, member in enumerate(state.enemy_members):
            member.hp = 0 if index == dead else 20
            member.block = 0 if index == dead else 1
            member.vulnerable = 0 if index == dead else vulnerable
        state.enemy_block, state.enemy_vulnerable = 1, vulnerable
        state.rng = RNG(seed)
        after = step(state, PlayCard(0))
        results = []
        for index in range(4):
            after.switch_enemy(index)
            results.append({"hp": after.enemy_hp, "block": after.enemy_block,
                            "python_vulnerable": after.enemy_vulnerable,
                            "vulnerable": 0 if after.enemy_hp == 0 else min(3, after.enemy_vulnerable)})
        cases.append({"kind": kind, "rows": rows, "boss": boss, "dead": dead,
                      "scope": scope, "strength": strength, "weak": weak,
                      "vulnerable": vulnerable, "seed": seed,
                      "after": {"enemies": results, "weak": after.player_weak,
                                "energy": after.energy, "hand": after.hand,
                                "discard": after.discard_pile, "rng_state": after.rng.state}})
    return {"schema_version": 1, "reference": "engine._resolve ENEMY_ROW/ALL_ENEMIES; actual step/PlayCard",
            "classification": "python_area_parity_with_official_status_cap_and_defeat_corrections",
            "cases": cases}


def attachment_fixtures(parent_cards=None):
    """Actual attachment and defeat ability, optionally through the real catalog card."""
    from spire_rl.game.content.board_game.powers.corpse_explosion import POWER
    from spire_rl.game.definitions import DamageKind
    def snapshot(state):
        state = state.clone()
        enemies = []
        attached = []
        for i in range(4):
            state.switch_enemy(i)
            enemies.append({"hp": state.enemy_hp, "block": 0 if state.enemy_hp == 0 else state.enemy_block,
                "poison": 0 if state.enemy_hp == 0 else state.enemy_poison, "vulnerable": 0 if state.enemy_hp == 0 else state.enemy_vulnerable})
            attached.extend({"enemy": i, "card": key} for _, key in state.enemy_attached_cards)
        return {"enemies": enemies, "attached": attached, "discard": state.discard_pile,
            "hand": state.hand, "energy": state.energy, "weak": state.player_weak,
            "cards_played": state.cards_played_this_turn, "attacks_played": state.attacks_played_this_turn,
            "rng_state": state.rng.state}
    generic = tuple(CardDefinition(f"probe-{damage}", 0, (Effect(EffectType.ATTACH_CARD_TO_ENEMY, damage, Target.ENEMY, power=POWER),), card_kind=CardKind.SKILL) for damage in (6, 10))
    cases = []
    for card, rows, boss, target, hp, block, seed in product(parent_cards or generic, ((0, 0, 1, 1), (0, 1, 0, 1)), (None, 3), (0, 2), (5, 20), (0, 3), (0, 42)):
        damage = next(effect.amount for effect in card.effects if effect.type == EffectType.ATTACH_CARD_TO_ENEMY)
        kill = CardDefinition("kill", 0, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY, damage_kind=DamageKind.THORNS),), card_kind=CardKind.SKILL)
        enemies = tuple(EnemyDefinition(f"e{i}", 1 if i == target else hp, 0) for i in range(4))
        state = new_game(deck=(), cards={card.key: card, kill.key: kill}, enemies=enemies, enemy_rows=rows, boss_enemy_index=boss, player_hp=10)
        state.hand, state.energy, state.player_strength, state.player_weak, state.rng = [card.key, kill.key], 6, 8, 1, RNG(seed)
        for i, member in enumerate(state.enemy_members):
            member.block, member.vulnerable = (0 if i == target else block), 3
        state.enemy_block, state.enemy_vulnerable = (0 if target == 0 else block), 3
        state.switch_enemy(target)
        state.enemy_block, state.enemy_vulnerable = 0, 3
        attached = step(state, PlayCard(0, enemy_index=target))
        before = snapshot(attached)
        killed = step(attached, PlayCard(attached.hand.index("kill"), enemy_index=target))
        raw = snapshot(killed)
        expected = {**raw, "discard": [key for key in raw["discard"] if key != card.key] + [card.key]}
        cases.append({"key": card.key, "damage": damage, "rows": rows, "boss": boss, "target": target,
            "hp": hp, "block": block, "seed": seed, "attached": before, "python_after": raw, "after": expected})
    return {"schema_version": 1, "reference": "actual ATTACH_CARD_TO_ENEMY, named defeat Power, real PlayCard defeat and deferred row damage; optional named card; native p.12 deferred attachment discard and defeat token cleanup corrections", "cases": cases}


if __name__ == "__main__":
    import argparse
    import importlib
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--attachments", action="store_true")
    parser.add_argument("--card", choices=("corpse_explosion",))
    args = parser.parse_args()
    if args.card:
        module = importlib.import_module(f"spire_rl.game.content.board_game.cards.{args.card}")
        data, name = attachment_fixtures((module.CARD, module.UPGRADED)), args.card
    elif args.attachments:
        data, name = attachment_fixtures(), "card_attachments"
    else:
        data, name = fixtures(), "enemy_area"
    destination = Path(__file__).resolve().parents[1] / f"elixir/test/fixtures/{name}.json"
    destination.write_text(json.dumps(data, separators=(",", ":")) + "\n")
