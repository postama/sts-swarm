"""Shared sequential draw/discard-pair fixtures with immediate discard callbacks."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, DiscardCard, Effect, EffectType, PowerDefinition, Target, Trigger, TriggeredEffect, legal_actions, new_game, step
from spire_rl.game.engine import _resolve, _trigger
from spire_rl.game.rng import RNG
from spire_rl.game.content.board_game.cards.reflex import CARD as REFLEX
from spire_rl.game.content.board_game.powers.after_image import POWER as AFTER_IMAGE


def fixtures(*, power=None, stacks=(1, 2, 3)):
    reference = 'synthetic scaled TURN_START_AFTER_DRAW Power' if power is None else f'actual Power {power.key}'
    if power is None:
        power = PowerDefinition('pairs', (), (TriggeredEffect(Trigger.TURN_START_AFTER_DRAW, 1.0,
            (Effect(EffectType.DRAW_THEN_DISCARD_CHOICE, 1, Target.SELF),), scale_with_power_stacks=True),))
    cases = []
    for amount, draw_count, blocked, seed, mode, policy in product(stacks, (0, 2, 4), (False, True), (0, 42), ('none', 'reflex', 'reflex_after_image'), ('first', 'last')):
        draw = [f'draw-{i}' for i in range(draw_count)]
        cards = {key: CardDefinition(key, 0, ()) for key in draw + ['held']}
        cards[REFLEX.key] = REFLEX
        state = new_game(deck=(), cards=cards, enemy_hp=100, enemy_attack=0)
        state.hand = ([] if mode == 'none' else [REFLEX.key]) + ['held']
        state.draw_pile, state.no_draw, state.rng = list(draw), blocked, RNG(seed)
        state.block = 19 if mode == 'reflex_after_image' else 0
        if mode == 'reflex_after_image':
            _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=AFTER_IMAGE))
        _resolve(state, Effect(EffectType.APPLY_POWER, amount, Target.SELF, power=power))
        def snapshot(s):
            return {'hand': list(s.hand), 'draw': list(s.draw_pile), 'discard': list(s.discard_pile), 'exhaust': list(s.exhaust_pile),
                    'python_block': s.block, 'block': min(20, s.block), 'manual_discards': s.cards_discarded_this_turn,
                    'waiting': bool(s.pending_discard_count), 'rng_state': s.rng.state}
        before = snapshot(state)
        _trigger(state, Trigger.TURN_START_AFTER_DRAW)
        first = snapshot(state)
        steps = []
        while actions := [a for a in legal_actions(state) if isinstance(a, DiscardCard)]:
            action = actions[0] if policy == 'first' else actions[-1]
            selected = state.hand[action.hand_index]
            state = step(state, action)
            steps.append({'selected': selected, 'after': snapshot(state)})
        cases.append({'stacks': amount, 'mode': mode, 'seed': seed, 'blocked': blocked, 'before': before, 'first': first, 'steps': steps})
    return {'schema_version': 1, 'reference': reference + '; actual _trigger/DiscardCard/_on_manual_discard; Reflex and After Image callbacks before next pair',
            'classification': 'python_pair_order_with_official_block_cap', 'cases': cases}


if __name__ == '__main__':
    destination = Path(__file__).resolve().parents[1] / 'elixir/test/fixtures/draw_discard_pairs.json'
    destination.write_text(json.dumps(fixtures(), separators=(',', ':')) + '\n')
