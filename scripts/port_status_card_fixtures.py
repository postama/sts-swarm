"""Parameterized actual Status/Curse and unplayable-option fixtures."""
import argparse
import importlib
import json
from itertools import product
from pathlib import Path
from unittest.mock import patch
from spire_rl.game import CardDefinition, CardKind, Effect, EffectType, Target, PlayCard, ChooseCardOption, ChooseEnemyTarget, legal_actions, new_game, step
from spire_rl.game.engine import _draw, _resolve, _resolve_end_turn_events
from spire_rl.game.rng import RNG

DEFAULT_NAMES = ('burn', 'dazed', 'slimed', 'void_card', 'duality_2_block', 'duality_2_damage', 'gremlin_horn_draw_a_card', 'gremlin_horn_gain_energy')
OPTION_NAMES = DEFAULT_NAMES[4:] + ("snecko_eye_draw_two_cards", "snecko_eye_gain_dazed")


def snapshot(state, key):
    present = state.hand + state.draw_pile + state.discard_pile + state.exhaust_pile + state.active_powers
    return {'hp': state.player_hp, 'block': state.block, 'energy': state.energy,
            'weak': state.player_weak, 'vulnerable': state.player_vulnerable,
            'hand': state.hand, 'draw': state.draw_pile, 'discard': state.discard_pile,
            'exhaust': state.exhaust_pile, 'supply': [] if key in present else [key], 'rng_state': state.rng.state}


def fixtures(names=DEFAULT_NAMES, option_draw_sizes=(1,), defer_parent_cleanup=False):
    cases, options = [], []
    for name in names:
        card = importlib.import_module(f'spire_rl.game.content.board_game.cards.{name}').CARD
        idle = CardDefinition('idle', 0, ())
        for energy, block, weak, vulnerable, seed in product((0, 1, 6), (0, 1, 19), (0, 1), (0, 1), (0, 42)):
            state = new_game(deck=(), cards={card.key: card, 'idle': idle}, player_hp=10, enemy_hp=100, enemy_attack=0)
            state.hand, state.energy, state.block = [card.key, 'idle'], energy, block
            state.player_weak, state.player_vulnerable, state.rng = weak, vulnerable, RNG(seed)
            before = snapshot(state, card.key)
            playable = PlayCard(0) in legal_actions(state)
            played = snapshot(step(state, PlayCard(0)), card.key) if playable else None
            exhausted = state.clone()
            _resolve(exhausted, Effect(EffectType.EXHAUST_CHOSEN_CARDS, 1, Target.SELF), chosen_hand_indices=(0,))
            drawn = state.clone()
            drawn.hand, drawn.draw_pile = ['idle'], [card.key]
            _draw(drawn, 1)
            cleanup = state.clone()
            with patch('spire_rl.game.engine._finish_end_turn_enemy_phase'):
                _resolve_end_turn_events(cleanup, ())
            cases.append({'name': name, 'key': card.key,
                          'definition': {'cost': card.cost, 'kind': card.kind.name.lower(), 'purgeable': card.purgeable,
                                         'ethereal': card.ethereal, 'playable': card.playable,
                                         'removal_effects': [{'type': e.type.name.lower(), 'target': e.target.name.lower(), 'amount': e.amount} for e in card.on_master_deck_remove_effects]}, 'before': before, 'playable': playable, 'played': played,
                          'exhausted': snapshot(exhausted, card.key), 'drawn': snapshot(drawn, card.key),
                          'cleanup': snapshot(cleanup, card.key)})
        if name in OPTION_NAMES:
            for energy, block, dexterity, strength, weak, vulnerable, draw_size in product((0, 5, 6), (0, 19, 20), (0, 3), (0, 8), (0, 1), (0, 1), option_draw_sizes):
                parent = CardDefinition('parent', 0, (Effect(EffectType.CHOOSE_CARD_OPTION, 0, Target.SELF, options=(card,)),), card_kind=CardKind.SKILL)
                draw = ['idle'] if draw_size == 1 else [f'draw{i}' for i in range(draw_size)]
                draw_cards = {key: idle for key in draw}
                state = new_game(deck=(), cards={**draw_cards, 'parent': parent, card.key: card, 'idle': idle}, player_hp=10, enemy_hp=100, enemy_attack=0)
                state.hand, state.draw_pile = ['parent'], draw
                state.energy, state.block, state.player_dexterity = energy, block, dexterity
                state.player_strength, state.player_weak, state.enemy_vulnerable = strength, weak, vulnerable
                waiting = step(state, PlayCard(0))
                def finish_option(checkpoint):
                    done = step(checkpoint, ChooseCardOption(0))
                    targets = [a for a in legal_actions(done) if isinstance(a, ChooseEnemyTarget)]
                    if targets: done = step(done, targets[0])
                    return done
                raw = finish_option(waiting)
                if defer_parent_cleanup:
                    held = waiting.clone()
                    held.discard_pile.remove('parent')
                    after = finish_option(held)
                    after.discard_pile.append('parent')
                else:
                    after = raw
                options.append({'key': card.key, 'draw_before': draw, 'energy': energy, 'block': block, 'dexterity': dexterity,
                                'strength': strength, 'weak': weak, 'vulnerable': vulnerable,
                                'after': {'python_hand': raw.hand, 'python_draw': raw.draw_pile, 'python_discard': raw.discard_pile, 'python_rng_state': raw.rng.state, 'discard': after.discard_pile, 'energy': after.energy, 'block': min(20, after.block), 'python_block': after.block,
                                          'hp': after.enemy_hp, 'weak': after.player_weak, 'vulnerable': after.enemy_vulnerable,
                                          'hand': after.hand, 'draw': after.draw_pile}})
    return {'schema_version': 1, 'defer_parent_cleanup': defer_parent_cleanup, 'reference': 'actual card definitions; step/PlayCard and option choice; _draw/_resolve/_resolve_end_turn_events; optional explicit parent-cleanup correction retains raw source outcomes',
            'cases': cases, 'options': options}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--cards', nargs='+', default=DEFAULT_NAMES)
    parser.add_argument('--defer-parent-cleanup', action='store_true')
    parser.add_argument('--option-draw-sizes', nargs='+', type=int, default=[1])
    parser.add_argument('--output', type=Path, default=Path(__file__).resolve().parents[1] / 'elixir/test/fixtures/status_cards.json')
    args = parser.parse_args()
    args.output.write_text(json.dumps(fixtures(args.cards, option_draw_sizes=args.option_draw_sizes, defer_parent_cleanup=args.defer_parent_cleanup), separators=(',', ':')) + '\n')
