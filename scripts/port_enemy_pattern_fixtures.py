"""Real Python enemy-pattern replays with explicit round-roll coupling for script-only enemies."""
import json
from itertools import product
from pathlib import Path

from spire_rl.game import Effect, EffectType, EndTurn, EnemyDefinition, Target, new_game, step
from spire_rl.game.definitions import EnemyMove, ScriptedEnemyMove
from spire_rl.game.engine import _current_enemy_move, _set_enemy_move_for_roll


def effect(op, amount=1):
    return Effect({"hit": EffectType.DEAL_DAMAGE, "block": EffectType.GAIN_BLOCK,
                   "strength": EffectType.GAIN_STRENGTH}[op], amount,
                  Target.PLAYER if op == "hit" else Target.ENEMY)


def definition(kind):
    die = (EnemyMove("jab", (1, 2, 3), (effect("hit"),)),
           EnemyMove("grow-hit", (4, 5, 6), (effect("strength"), effect("hit", 2)),
                     intent_effects=(effect("block", 2),)))
    if kind == "die":
        return EnemyDefinition(kind, 30, 0, moves=die)
    if kind == "hybrid":
        return EnemyDefinition(kind, 30, 0, moves=die, scripted_moves=(
            ScriptedEnemyMove("open-block", (effect("block"),)),
            ScriptedEnemyMove("open-grow", (effect("strength"),))))
    if kind == "loop":
        return EnemyDefinition(kind, 30, 0, scripted_moves=(
            ScriptedEnemyMove("open-block", (effect("block"),)),
            ScriptedEnemyMove("jab", (effect("hit"),)),
            ScriptedEnemyMove("grow-hit", (effect("strength"), effect("hit", 2)))), scripted_loop_start=1)
    return EnemyDefinition(kind, 30, 0, scripted_moves=(
        ScriptedEnemyMove("jump", (effect("block"),), next_move_index=2),
        ScriptedEnemyMove("unused", (effect("hit", 7),)),
        ScriptedEnemyMove("return", (effect("hit"),), next_move_index=0)))


def couple_roll(state, enemy):
    if not enemy.moves:
        roll = int(state.rng.random() * 6) + 1
        _set_enemy_move_for_roll(state, roll)
        state.initial_die_roll = roll


def snapshot(state):
    move = _current_enemy_move(state)
    return {"hp": state.player_hp, "enemy_block": state.enemy_block, "enemy_strength": state.enemy_strength,
            "turn": state.turn, "turns_taken": state.enemy_turns_taken,
            "forced_index": state.enemy_forced_move_index, "index": state.enemy_move_index,
            "kind": "script" if isinstance(move, ScriptedEnemyMove) else "die",
            "face": state.enemy_roll, "rng_state": state.rng.state}


def fixtures():
    cases = []
    for kind in ("die", "hybrid", "loop", "jump"):
        for seed in (0, 1, 42):
            enemy = definition(kind)
            state = new_game(deck=(), enemy=enemy, seed=seed, player_hp=100, player_max_hp=100)
            couple_roll(state, enemy)
            initial = snapshot(state)
            turns = []
            for _ in range(8):
                state = step(state, EndTurn())
                couple_roll(state, enemy)
                turns.append(snapshot(state))
            cases.append({"kind": kind, "seed": seed, "coupled_round_roll": not bool(enemy.moves),
                          "initial": initial, "turns": turns})
    return {"schema_version": 1, "classification": "python_parity_with_explicit_round_roll_coupling",
            "cases": cases}


def monster_fixtures(keys, *, seeds=(0, 1, 42), rounds=4):
    """Replay actual named enemies, with a shared roll even for fixed actions."""
    from spire_rl.game import legal_actions
    from spire_rl.game.content.board_game.enemies import ENEMIES
    from spire_rl.game.engine import _enemy_intended_hit_count

    def visible(state):
        return {
            "hp": state.player_hp,
            "weak": state.player_weak,
            "vulnerable": state.player_vulnerable,
            "enemy_hp": state.enemy_hp,
            "enemy_block": state.enemy_block,
            "enemy_strength": state.enemy_strength,
            "intent_hits": _enemy_intended_hit_count(state),
            "face": state.enemy_roll,
            "hand": state.hand,
            "draw_count": len(state.draw_pile),
            "discard": state.discard_pile,
            "end_turn": EndTurn() in legal_actions(state),
        }

    cases = []
    for key, seed in product(sorted(keys), seeds):
        enemy = ENEMIES[key]
        state = new_game(deck=(), enemy=enemy, hand_size=1, seed=seed,
                         player_hp=100, player_max_hp=100)
        couple_roll(state, enemy)
        frames = [visible(state)]
        for _ in range(rounds):
            state = step(state, EndTurn())
            couple_roll(state, enemy)
            frames.append(visible(state))
        case = {"key": key, "seed": seed, "frames": frames}
        if key in {"BGMaw", "BGMaw_a7"}:
            # Rulebook v2.30 p. 14: both 2-damage bites are doubled by the
            # opening Vulnerable. Python consumes it after only the first bite.
            case["rules_hp"] = [frame["hp"] - (2 if round_index >= 2 else 0)
                                for round_index, frame in enumerate(frames)]
        if key == "BGWrithingMass":
            # Rulebook v2.30 p. 14: Vulnerable doubles both hits of face 3.
            extra = 0
            case["rules_hp"] = [frames[0]["hp"]]
            for before, after in zip(frames, frames[1:]):
                if before["vulnerable"] and before["face"] == 3:
                    extra += 3
                case["rules_hp"].append(after["hp"] - extra)
        cases.append(case)
    return {"schema_version": 1, "cases": cases}


def encounter_fixtures():
    """Snapshot the slots and rewards of every frozen base and generated lineup."""
    from dataclasses import fields, is_dataclass
    from spire_rl.game.content.board_game.boss_encounters import BOSS_FACTORIES
    from spire_rl.game.content.board_game.encounters import ASCENSION_FACTORIES, ENCOUNTERS
    from spire_rl.game.content.board_game.enemies import ENEMIES
    from spire_rl.game.definitions import PowerDefinition

    def powers(value):
        if isinstance(value, PowerDefinition):
            yield value.key
        if is_dataclass(value):
            for field in fields(value):
                yield from powers(getattr(value, field.name))
        elif isinstance(value, (tuple, list)):
            for entry in value:
                yield from powers(entry)

    def snapshot(encounter):
        pools = encounter.variant_pools or (None,) * len(encounter.enemies)
        reward = encounter.reward
        return {
            "slots": [[enemy.key, row, pool.key if pool else None]
                      for enemy, row, pool in zip(encounter.enemies, encounter.rows, pools)],
            "reward": {field: getattr(reward, field)
                       for field in ("key", "gold", "potion", "relic", "upgrade")},
        }

    factories = BOSS_FACTORIES | ASCENSION_FACTORIES
    return {
        "schema_version": 1,
        "enemy_powers": sorted({key for enemy in ENEMIES.values() for key in powers(enemy)}),
        "base": {key: snapshot(encounter) for key, encounter in sorted(ENCOUNTERS.items())},
        "generated": [[key, level, snapshot(factory(level))]
                      for key, factory in sorted(factories.items()) for level in range(21)],
        "pools": {pool.key: [enemy.key for enemy in pool.variants]
                  for _, encounter in sorted(ENCOUNTERS.items())
                  for pool in encounter.variant_pools if pool},
    }


def summon_fixtures(keys, *, seed=42, rounds=5):
    """Named summon-combat checkpoints independent of the selected physical variant."""
    from spire_rl.game.content.board_game.enemies import ENEMIES

    def visible(state):
        return {
            "hp": state.player_hp,
            "enemy_hp": state.enemy_hp,
            "gold": state.player_gold,
            "escaped": state.enemy_escaped,
            "summons": len([m for m in state.enemy_members if m.summoner_index == 0]),
            "living_summons": len([m for m in state.enemy_members if m.summoner_index == 0 and m.hp > 0]),
            "terminal": state.terminal,
        }

    cases = []
    for key in sorted(keys):
        enemy = ENEMIES[key]
        state = new_game(deck=(), enemy=enemy, hand_size=1, seed=seed,
                         player_hp=1000, player_max_hp=1000, player_gold=5)
        frames = [visible(state)]
        for _ in range(rounds):
            if state.terminal:
                break
            state = step(state, EndTurn())
            frames.append(visible(state))
        if key in {"BGTheCollector", "BGTheCollector_a10"}:
            # Official board order puts both Torch Heads before each Strength grant.
            # Python takes the Collector's action first.
            fireballs = (2, *range(6, rounds + 1, 3))
            for index, frame in enumerate(frames):
                frame["rules_hp"] = frame["hp"] + 2 * sum(turn <= index for turn in fireballs)
        cases.append({"key": key, "seed": seed, "frames": frames})
    return {"schema_version": 1, "cases": cases}


def facing_fixtures(keys, *, row_paths=((0, 0, 0, 0), (1, 1, 1, 1), (1, 0, 1, 0)), seed=42):
    """Replay named lineups with a Facing choice, keeping the rows from their roster."""
    from spire_rl.game import ChooseCardOption, legal_actions
    from spire_rl.game.content.board_game.encounters import ENCOUNTERS
    from spire_rl.game.content.board_game.powers.zero_damage import POWER as ZERO_DAMAGE

    def visible(state):
        return {
            "hp": state.player_hp,
            "energy": state.energy,
            "draw_blocked": state.no_draw,
            "damage_blocked": state.power_stacks.get(ZERO_DAMAGE.key, 0) > 0,
            "hand": sorted(state.hand),
            "discard": sorted(state.discard_pile),
            "draw_count": len(state.draw_pile),
            "enemies": [[member.hp, member.block, member.strength] for member in state.enemy_members],
        }

    cases = []
    for key, rows in product(keys, row_paths):
        encounter = ENCOUNTERS[key]
        state = new_game(deck=(), enemies=encounter.enemies, enemy_rows=encounter.rows,
                         hand_size=1, seed=seed, player_hp=100, player_max_hp=100)
        turns = []
        for row in rows:
            choices = {encounter.rows[state.pending_card_options[action.option_index].effects[0].amount]: action
                       for action in legal_actions(state) if isinstance(action, ChooseCardOption)}
            before = visible(state)
            state = step(state, choices[row])
            turns.append({"choices": sorted(choices), "row": row, "before": before, "after": visible(state)})
            state = step(state, EndTurn())
        cases.append({"key": key, "enemies": [enemy.key for enemy in encounter.enemies],
                      "seed": seed, "turns": turns})
    return {"schema_version": 1, "cases": cases}


def intent_fixtures(card_definitions=None, *, enemy_blocks=(0,), modifiers=((0, 0, 0, 0),)):
    """Selected declared hits, optional actual defensive card plays; no enemy catalog."""
    from itertools import product
    from spire_rl.game import PlayCard
    from spire_rl.game.engine import _attacking_enemy_count, _enemy_intended_hit_count, _target_enemy
    from spire_rl.game.rng import RNG
    cases = []
    for counts, damage, dead, seed, card, dexterity, block, enemy_block, statuses in product(
        ((0, 0, 0), (1, 0, 2), (3, 1, 0), (0, 2, 4)), (0, 2), (None, 0, 2), (0, 42),
        card_definitions or (None,), (0, 2) if card_definitions else (0,), (0, 19) if card_definitions else (0,), enemy_blocks, modifiers
    ):
        enemies = tuple(EnemyDefinition(f"e{i}", 100, 0, moves=(
            EnemyMove("selected", (1, 2, 3, 4, 5, 6), tuple(effect("hit", damage) for _ in range(n))),))
            for i, n in enumerate(counts))
        state = new_game(deck=(), cards={card.key: card} if card else {}, enemies=enemies, enemy_rows=(0, 1, 1), boss_enemy_index=2, player_hp=10)
        for i in range(3):
            with _target_enemy(state, i):
                _set_enemy_move_for_roll(state, 3)
                state.enemy_hp = 0 if i == dead else 100
                state.enemy_block, state.enemy_weak, state.enemy_vulnerable = enemy_block, statuses[2], statuses[3]
        state.hand = [card.key] if card else []
        state.energy, state.block, state.player_dexterity, state.rng = 3, block, dexterity, RNG(seed)
        state.player_strength, state.player_weak = statuses[:2]
        hits = []
        for i in range(3):
            with _target_enemy(state, i):
                hits.append(_enemy_intended_hit_count(state) if state.enemy_hp > 0 else 0)
        after = step(state, PlayCard(0)) if card else state
        enemies_after, blocks_after, weaks_after, vulnerables_after = [], [], [], []
        for i in range(3):
            with _target_enemy(after, i):
                enemies_after.append(after.enemy_hp)
                blocks_after.append(after.enemy_block)
                weaks_after.append(after.enemy_weak)
                vulnerables_after.append(after.enemy_vulnerable)
        cases.append({"counts": counts, "rows": (0, 1, 1), "boss": 2, "damage": damage, "dead": dead, "seed": seed,
            "key": card.key if card else None, "dexterity": dexterity, "block": block,
            "enemy_block": enemy_block, "strength": statuses[0], "weak": statuses[1], "enemy_weak": statuses[2], "vulnerable": statuses[3],
            "hits": hits, "attackers": _attacking_enemy_count(state),
            "after": {"enemy_hp": enemies_after, "enemy_block": blocks_after, "enemy_weak": weaks_after, "vulnerable": vulnerables_after, "weak": after.player_weak, "block": min(20, after.block), "python_block": after.block,
                "energy": after.energy, "hand": after.hand, "discard": after.discard_pile,
                "exhaust": after.exhaust_pile, "rng_state": after.rng.state}})
    return {"schema_version": 1, "reference": "actual selected Python moves, _enemy_intended_hit_count, _attacking_enemy_count and optional PlayCard; official Block cap", "cases": cases}


if __name__ == "__main__":
    import argparse
    import importlib
    parser = argparse.ArgumentParser()
    parser.add_argument("--intents", action="store_true")
    parser.add_argument("--card", choices=("dark_shackles", "flame_barrier"))
    parser.add_argument("--monsters", nargs="+", help="Frozen Python enemy keys to replay")
    parser.add_argument("--encounters", action="store_true")
    parser.add_argument("--summons", nargs="+", help="Frozen enemy keys for summon combat checkpoints")
    parser.add_argument("--facing", nargs="+", help="Frozen encounter keys that offer a Facing choice")
    args = parser.parse_args()
    if args.encounters:
        data, name = encounter_fixtures(), "encounter_catalog"
    elif args.facing:
        data, name = facing_fixtures(args.facing), "monster_facing"
    elif args.summons:
        data, name = summon_fixtures(args.summons), "monster_summons"
    elif args.monsters:
        data, name = monster_fixtures(args.monsters), "monster_catalog"
    elif args.card:
        module = importlib.import_module(f"spire_rl.game.content.board_game.cards.{args.card}")
        data, name = intent_fixtures((module.CARD, module.UPGRADED), **({"enemy_blocks": (0, 2), "modifiers": ((0, 0, 0, 0), (8, 1, 1, 1))} if args.card == "flame_barrier" else {})), args.card
    elif args.intents:
        data, name = intent_fixtures(), "enemy_intent_queries"
    else:
        data, name = fixtures(), "enemy_patterns"
    destination = Path(__file__).resolve().parents[1] / f"elixir/test/fixtures/{name}.json"
    destination.write_text(json.dumps(data, separators=(",", ":")) + "\n")
