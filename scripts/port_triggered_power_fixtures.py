"""Parameterized actual Power callback fixtures, separate from full-turn timing."""
import argparse
import importlib
import itertools
import json
from pathlib import Path
from spire_rl.game import ChooseEnemyTarget, legal_actions, step, CardDefinition, Effect, EffectType, Stance, Target, Trigger, new_game
from spire_rl.game.engine import _resolve, _trigger, _target_enemy
from spire_rl.game.rng import RNG
from spire_rl.game.definitions import EnemyDefinition
from .port_conclude_fixtures import snapshot as row_snapshot


def fixtures(name):
    if name == "timed_probe":
        return timed_callbacks()
    if name in ("wraith_form", "devotion", "the_bomb"):
        cards = importlib.import_module(f"spire_rl.game.content.board_game.cards.{name}")
        options = ({"prior_losses": (0,), "draw_sizes": (0, 6), "miracle_values": (0, 4, 5)}
                   if name == "devotion" else {})
        if name == "the_bomb":
            options = {"prior_losses": (0,), "trigger": Trigger.END_TURN_BEFORE_CARDS,
                       "enemy_count": 4, "enemy_hp_values": (5, 40), "enemy_blocks": (0, 4),
                       "modifiers": ((0, 0, 0), (8, 3, 3))}
        return timed_card_callbacks((cards.CARD, cards.UPGRADED),
            reference=f"cards.{name} and actual timed Power", **options)
    if name in ("evolve", "fire_breathing"):
        return drawn_card_callbacks(name)
    module = importlib.import_module(f"spire_rl.game.content.board_game.powers.{name}")
    if name == "deva_form":
        return miracle_callbacks(module.POWER)
    if name == "sadistic":
        return token_callbacks(module.POWER)
    if name == "juggernaut":
        return block_callbacks(module.POWER)
    if name == "panache":
        return row_callbacks(name, module.POWER, stack_values=(1, 3, 5, 8), hand_sizes=(0, 1, 3))
    if name == "omega":
        return row_callbacks(name, module.POWER, stack_values=(1, 5, 6, 11))
    if name in ("berserk", "a_thousand_cuts"):
        return row_callbacks(name, module.POWER)
    if name != "study":
        raise ValueError(f"Add the shared callback scenario for {name}")
    cases = []
    for stacks, stance, blocked, draw_count, seed in itertools.product((1, 2, 4), Stance, (False, True), (0, 1, 4), (0, 42)):
        keys = [f"draw-{i}" for i in range(draw_count)]
        cards = {k: CardDefinition(k, 0, ()) for k in keys}
        state = new_game(deck=(), cards=cards, enemy_hp=100, enemy_attack=0)
        state.hand, state.draw_pile, state.stance, state.no_draw = [], list(keys), stance, blocked
        state.rng = RNG(seed)
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=module.POWER))
        _trigger(state, Trigger.TURN_START_AFTER_DRAW)
        cases.append({"stacks": stacks, "stance": stance.name.lower(), "blocked": blocked, "draw": keys,
                      "seed": seed, "after": {"hand": state.hand, "draw": state.draw_pile,
                      "stacks": state.power_stacks[module.POWER.key], "rng_state": state.rng.state}})
    return {"schema_version": 1, "reference": f"actual powers.{name}; _resolve/APPLY_POWER and _trigger/TURN_START_AFTER_DRAW", "cases": cases}


def row_callbacks(name, power, *, stack_values=(1, 2, 4), hand_sizes=(0,)):
    trigger = {"berserk": Trigger.CARD_EXHAUST, "a_thousand_cuts": Trigger.DRAW_PILE_SHUFFLED, "omega": Trigger.END_TURN_BEFORE_CARDS, "panache": Trigger.END_TURN_BEFORE_CARDS}[name]
    cases = []
    for stacks, block, modifiers, seed, hand_size in itertools.product(stack_values, (0, 1, 3), ((0, 0, 0), (8, 3, 3)), (0, 42), hand_sizes):
        enemies = tuple(EnemyDefinition(f"e{i}", 100, 0) for i in range(4))
        state = new_game(deck=(), cards={"idle": CardDefinition("idle", 0, ())}, enemies=enemies, enemy_rows=(0, 0, 1, 1), boss_enemy_index=3)
        state.hand = ["idle"] * hand_size
        state.player_strength, state.player_weak, state.enemy_vulnerable = modifiers
        state.enemy_block, state.rng = block, RNG(seed)
        for member in state.enemy_members:
            member.block, member.vulnerable = block, modifiers[2]
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=power))
        _trigger(state, trigger)
        actions = [a for a in legal_actions(state) if isinstance(a, ChooseEnemyTarget)]
        cases.append({"hand_size": hand_size, "after_trigger": row_snapshot(state), "stacks": stacks, "block": block, "strength": modifiers[0], "weak": modifiers[1],
                      "vulnerable": modifiers[2], "seed": seed, "targets": [a.enemy_index for a in actions],
                      "choices": [{"target": a.enemy_index, "after": row_snapshot(step(state, a))} for a in actions]})
    return {"schema_version": 1, "reference": f"actual powers.{name}; APPLY_POWER, _trigger/{trigger.name}, ChooseEnemyTarget", "cases": cases}


def block_callbacks(power):
    cases = []
    for stacks, block, amount, enemy_block in itertools.product((1, 2, 3), (0, 18, 19, 20), (0, 1, 3), (0, 2)):
        enemies = tuple(EnemyDefinition(f"e{i}", 100, 0) for i in range(2))
        state = new_game(deck=(), cards={}, enemies=enemies)
        state.block, state.player_strength, state.player_weak = block, 8, 1
        state.enemy_block, state.enemy_vulnerable = enemy_block, 1
        for member in state.enemy_members:
            member.block, member.vulnerable = enemy_block, 1
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=power))
        _resolve(state, Effect(EffectType.GAIN_BLOCK, amount, Target.SELF))
        actions = [a for a in legal_actions(state) if isinstance(a, ChooseEnemyTarget)]
        corrected_block = min(20, block + amount)
        targets = [0, 1] if corrected_block > block else []
        outcomes = []
        for target in targets:
            after = [{"hp": 100 - max(0, stacks - enemy_block) if i == target else 100,
                      "block": max(0, enemy_block - stacks) if i == target else enemy_block} for i in range(2)]
            outcomes.append({"target": target, "enemies": after})
        cases.append({"stacks": stacks, "block": block, "amount": amount, "enemy_block": enemy_block,
                      "python_block": state.block, "python_targets": [a.enemy_index for a in actions],
                      "block_after": corrected_block, "targets": targets, "outcomes": outcomes,
                      "classification": "actual_positive_gain_cap_correction" if state.block != corrected_block or [a.enemy_index for a in actions] != targets else "python_callback_parity"})
    return {"schema_version": 1, "reference": "actual powers.juggernaut and _resolve/GAIN_BLOCK; corrected actual-gain expectations from imported card text and rulebook v2.30 Block cap", "cases": cases}


def token_callbacks(power):
    cases = []
    for stacks, resource, near_cap, amount, block, target in itertools.product((1, 3), ("weak", "vulnerable", "poison"), (0, 1, 2), (0, 1, 3), (0, 2), (0, 1)):
        cap = 30 if resource == "poison" else 3
        initial_count = (0, cap - 1, cap)[near_cap]
        op = {"weak": EffectType.APPLY_WEAK, "vulnerable": EffectType.APPLY_VULNERABLE, "poison": EffectType.APPLY_POISON}[resource]
        state = new_game(deck=(), cards={}, enemies=tuple(EnemyDefinition(f"e{i}", 100, 0) for i in range(2)))
        state.player_strength, state.player_weak, state.enemy_block = 8, 1, block
        for member in state.enemy_members:
            member.block = block
        with _target_enemy(state, target):
            _resolve(state, Effect(op, initial_count, Target.ENEMY))
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=power))
        with _target_enemy(state, target):
            _resolve(state, Effect(op, amount, Target.ENEMY))
        after = []
        for i, member in enumerate(state.enemy_members):
            active = i == state.active_enemy_index
            after.append({"hp": state.enemy_hp if active else member.hp, "block": state.enemy_block if active else member.block,
                          "weak": state.enemy_weak if active else member.weak,
                          "vulnerable": state.enemy_vulnerable if active else member.vulnerable,
                          "poison": state.enemy_poison if active else member.poison})
        cases.append({"stacks": stacks, "resource": resource, "initial_count": initial_count, "amount": amount,
                      "block": block, "target": target, "after": after, "rng_state": state.rng.state})
    return {"schema_version": 1, "reference": "actual powers.sadistic; APPLY_POWER and positive-token recipient callbacks", "cases": cases}




def draw_filter_fixtures():
    """Shared kind/tag union matching against Python's actual draw-trigger predicate."""
    from spire_rl.game import CardKind, CardTag, TriggeredEffect
    from spire_rl.game.engine import _matches_drawn_card
    cases = []
    for kinds, tags, kind, tagged in itertools.product(((), (CardKind.CURSE,)), ((), (CardTag.BOARD_GAME_STATUS,)), tuple(CardKind), (False, True)):
        trigger = TriggeredEffect(Trigger.CARD_DRAW, 1.0, (), drawn_card_kinds=kinds, drawn_card_tags=tags)
        card = CardDefinition('drawn', 0, (), card_kind=kind, tags=(CardTag.BOARD_GAME_STATUS,) if tagged else ())
        cases.append({'kinds': [k.name.lower() for k in kinds], 'tags': ['board_game_status'] if tags else [],
                      'kind': kind.name.lower(), 'tagged': tagged, 'matches': _matches_drawn_card(trigger, card),
                      'missing_matches': _matches_drawn_card(trigger, None)})
    return {'schema_version': 1, 'reference': 'engine._matches_drawn_card and actual TriggeredEffect drawn_card_kinds/tags', 'cases': cases}


def drawn_card_callbacks(name):
    """Actual Evolve/Fire Breathing callbacks from captured source-card definitions."""
    from spire_rl.game.engine import _flush_deferred_effects, _matches_drawn_card
    module = importlib.import_module(f'spire_rl.game.content.board_game.cards.{name}')
    power = module.POWER
    cases = []
    for stacks, drawn_name, draw_size, blocked, seed in itertools.product((1, 2, 5), ('dazed', 'clumsy', 'duality_2_block', 'strike_red', 'void_card'), (0, 1, 4), (False, True), (0, 42)):
        drawn = importlib.import_module(f'spire_rl.game.content.board_game.cards.{drawn_name}').CARD
        draw = [f'draw-{i}' for i in range(draw_size)]
        cards = {key: CardDefinition(key, 0, ()) for key in draw + ['old']}
        cards[drawn.key] = drawn
        state = new_game(deck=(), cards=cards, enemies=tuple(EnemyDefinition(f'e{i}', 100, 0) for i in range(4)), enemy_rows=(0, 0, 1, 1), boss_enemy_index=3)
        state.hand, state.draw_pile, state.discard_pile = [], list(draw), ['old']
        state.no_draw, state.rng = blocked, RNG(seed)
        strength, weak, vulnerable = (8, 3, 3) if seed else (0, 0, 0)
        block = 3 if draw_size else 0
        state.player_strength, state.player_weak, state.enemy_vulnerable, state.enemy_block = strength, weak, vulnerable, block
        for enemy in state.enemy_members:
            enemy.block, enemy.vulnerable = block, vulnerable
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=power))
        _trigger(state, Trigger.CARD_DRAW, drawn_card=drawn)
        _flush_deferred_effects(state)
        def snapshot(s):
            result = row_snapshot(s)
            result['draw'] = list(s.draw_pile)
            return result
        actions = [a for a in legal_actions(state) if isinstance(a, ChooseEnemyTarget)]
        cases.append({'stacks': stacks, 'drawn_key': drawn.key, 'draw': draw, 'blocked': blocked, 'seed': seed,
                      'strength': strength, 'weak': weak, 'vulnerable': vulnerable, 'block': block,
                      'eligible': _matches_drawn_card(power.triggered_effects[0], drawn), 'waiting': snapshot(state),
                      'targets': [a.enemy_index for a in actions],
                      'choices': [{'target': a.enemy_index, 'after': snapshot(step(state, a))} for a in actions]})
    return {'schema_version': 1, 'reference': f'actual cards.{name}.POWER; _trigger/CARD_DRAW with source definition and _flush_deferred_effects; callback-only final state', 'cases': cases}


def miracle_callbacks(power, *, trigger=Trigger.TURN_START, stack_values=(1, 2, 4)):
    """Shared capped token callbacks, preserving the non-card surplus convention."""
    cases = []
    for stacks, miracles, energy, seed in itertools.product(stack_values, (0, 4, 5), (0, 3, 6), (0, 42)):
        state = new_game(deck=(), cards={}, enemy_hp=100, enemy_attack=0)
        state.miracles, state.energy, state.rng = miracles, energy, RNG(seed)
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=power))
        checkpoints = []
        for _ in range(3):
            _trigger(state, trigger)
            checkpoints.append({"miracles": state.miracles, "energy": state.energy, "rng_state": state.rng.state})
        cases.append({"stacks": stacks, "miracles": miracles, "energy": energy, "seed": seed, "checkpoints": checkpoints})
    return {"schema_version": 1, "reference": f"actual {power.key}; APPLY_POWER and _trigger/{trigger.name}; callback-only repeated grants", "cases": cases}


def timed_card_callbacks(card_definitions, *, reference, prior_losses=(0, 1, 2),
                         draw_sizes=(0,), miracle_values=(0,), ticks=5,
                         trigger=Trigger.TURN_START_AFTER_DRAW, enemy_count=1,
                         enemy_hp_values=(100,), enemy_blocks=(0,), modifiers=((0, 0, 0),)):
    """Actual plays and repeated early reset/post-draw callbacks, without opening draws."""
    from spire_rl.game import PlayCard
    cases = []
    for card, lost, draw_size, miracles, seed, enemy_hp, enemy_block, modifier in itertools.product(
        card_definitions, prior_losses, draw_sizes, miracle_values, (0, 42),
        enemy_hp_values, enemy_blocks, modifiers
    ):
        draw = [f"draw-{i}" for i in range(draw_size)]
        cards = {key: CardDefinition(key, 0, ()) for key in draw}
        cards[card.key] = card
        state = new_game(deck=(), cards=cards, player_hp=10,
                         enemies=tuple(EnemyDefinition(f"e{i}", 100, 0) for i in range(enemy_count)),
                         enemy_rows=tuple(i // 2 for i in range(enemy_count)),
                         boss_enemy_index=enemy_count - 1 if enemy_count > 1 else None)
        state.player_strength, state.player_weak, vulnerable = modifier
        state.enemy_hp, state.enemy_block, state.enemy_vulnerable = enemy_hp, enemy_block, vulnerable
        for member in state.enemy_members:
            member.hp, member.block, member.vulnerable = enemy_hp, enemy_block, vulnerable
        state.hand, state.draw_pile, state.energy, state.miracles = [card.key], list(draw), 6, miracles
        state.rng = RNG(seed)
        _resolve(state, Effect(EffectType.LOSE_HP, lost, Target.SELF))
        state = step(state, PlayCard(0))
        def snapshot(s):
            result = {"hp": s.player_hp, "cap": s.player_hp_loss_cap_remaining,
                "hp_lost_this_turn": s.player_hp_lost_this_turn, "energy": s.energy,
                "miracles": s.miracles, "hand": list(s.hand), "draw": list(s.draw_pile),
                "discard": list(s.discard_pile), "exhaust": list(s.exhaust_pile),
                "powers": list(s.active_powers), "timed_instances": len(s.timed_power_instances),
                "rng_state": s.rng.state}
            if enemy_count > 1:
                result["enemies"] = row_snapshot(s)["enemies"]
                result["weak"] = s.player_weak
                for enemy in result["enemies"]:
                    if enemy["hp"] == 0:
                        enemy["vulnerable"], enemy["weak"] = 0, 0
            return result
        initial = snapshot(state)
        checkpoints = []
        for _ in range(ticks):
            if trigger == Trigger.TURN_START_AFTER_DRAW:
                _trigger(state, Trigger.TURN_START)
                state.player_hp_lost_this_turn = 0
            _trigger(state, trigger)
            checkpoints.append(snapshot(state))
        case = {"key": card.key, "lost": lost, "draw": draw, "miracles": miracles,
                "seed": seed, "initial": initial, "checkpoints": checkpoints}
        if enemy_count > 1:
            case.update(event="turn_end" if trigger == Trigger.END_TURN_BEFORE_CARDS else "turn_start",
                        enemy_count=enemy_count, enemy_hp=enemy_hp, enemy_block=enemy_block,
                        strength=modifier[0], weak=modifier[1], vulnerable=vulnerable)
        cases.append(case)
    return {"schema_version": 1, "reference": reference + "; actual PlayCard and timed callbacks; opening draw/energy reset omitted", "cases": cases}


def timed_callbacks():
    """Generic independent countdowns using the actual Python timed resolver."""
    from spire_rl.game.definitions import PowerDefinition, TriggeredEffect
    cases = []
    for durations, activation, trigger, seed in itertools.product(
        ((1,), (2,), (4,), (1, 3), (2, 4)),
        ("each_tick", "expiry_only", "except_final"),
        (Trigger.TURN_START_AFTER_DRAW, Trigger.END_TURN_BEFORE_CARDS), (0, 42)
    ):
        power = PowerDefinition("timed-probe", (), (
            TriggeredEffect(trigger, 1.0, (Effect(EffectType.GAIN_ENERGY, 1, Target.SELF),)),
        ), skip_final_timed_trigger=activation == "except_final",
            timed_trigger_on_expiry_only=activation == "expiry_only")
        state = new_game(deck=(), cards={}, enemy_hp=100, enemy_attack=0)
        state.rng = RNG(seed)
        for rounds in durations:
            _resolve(state, Effect(EffectType.APPLY_TIMED_POWER, rounds, Target.SELF, power=power))
        checkpoints = []
        for _ in range(6):
            state.energy = 0
            _trigger(state, trigger)
            checkpoints.append({"energy": state.energy,
                "remaining": sorted(n for _, n, _ in state.timed_power_instances), "rng_state": state.rng.state})
        cases.append({"durations": durations, "activation": activation,
                      "event": "turn_start" if trigger == Trigger.TURN_START_AFTER_DRAW else "turn_end",
                      "seed": seed, "checkpoints": checkpoints})
    return {"schema_version": 1, "reference": "actual engine APPLY_TIMED_POWER/_trigger; generic timed PowerDefinition policies", "cases": cases}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("power")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    args.output.write_text(json.dumps(fixtures(args.power), separators=(",", ":")) + "\n")
