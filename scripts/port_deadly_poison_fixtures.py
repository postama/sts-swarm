"""Actual Deadly Poison legal plays, shared-cap contention and end-turn HP loss."""
import itertools
import json
from pathlib import Path
from spire_rl.game import Effect, EffectType, PlayCard, Target, Trigger, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.deadly_poison import CARD, UPGRADED
from spire_rl.game.definitions import EnemyDefinition
from spire_rl.game.engine import _resolve, _target_enemy, _trigger
from spire_rl.game.rng import RNG


def snapshot(state):
    enemies = []
    for i, member in enumerate(state.enemy_members):
        active = i == state.active_enemy_index
        enemies.append({"hp": state.enemy_hp if active else member.hp,
            "block": state.enemy_block if active else member.block,
            "poison": state.enemy_poison if active else member.poison})
    return {"enemies": enemies, "energy": state.energy, "cards": state.cards_played_this_turn,
        "attacks": state.attacks_played_this_turn, "hand": state.hand,
        "discard": state.discard_pile, "rng_state": state.rng.state}


def fixtures(card_definitions=(CARD, UPGRADED), target_counts=(0, 1, 29, 30), other_counts=(0, 1, 10), snapshot_fn=snapshot):
    cases = []
    enemies = tuple(EnemyDefinition(f"e{i}", 100, 0) for i in range(2))
    for card, target, other, energy, seed in itertools.product(card_definitions, target_counts, other_counts, (0, 1), (0, 42)):
        if target + other > 30:
            continue
        state = new_game(deck=(), cards={card.key: card}, enemies=enemies)
        state.hand, state.energy, state.rng = [card.key], energy, RNG(seed)
        state.enemy_block = 7
        for member in state.enemy_members:
            member.block = 7
        for i, n in enumerate((target, other)):
            with _target_enemy(state, i):
                _resolve(state, Effect(EffectType.APPLY_POISON, n, Target.ENEMY))
        played = PlayCard(0, enemy_index=0) in legal_actions(state)
        if played:
            state = step(state, PlayCard(0, enemy_index=0))
        after_play = snapshot_fn(state)
        _trigger(state, Trigger.END_TURN_BEFORE_CARDS)
        cases.append({"key": card.key, "target": target, "other": other, "energy": energy,
            "seed": seed, "played": played, "after_play": after_play, "after_proc": snapshot_fn(state)})
    return {"schema_version": 1, "reference": "actual Deadly Poison CARD/UPGRADED; legal_actions, PlayCard and Poison callback",
        "classification": "python_catalog_and_poison_resource_parity", "cases": cases}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/deadly_poison.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
