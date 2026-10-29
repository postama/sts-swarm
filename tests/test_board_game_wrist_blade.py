import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardKind, EffectType, PlayCard, Resource, UseShiv, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, SLICE, STREAMLINE
from spire_rl.game.content.board_game.relics import RELICS, WRIST_BLADE


def test_wrist_blade_boosts_zero_cost_slice_and_shiv_separately():
    state = new_game(deck=(), cards=CARDS, relics=(WRIST_BLADE,),
                     enemy_hp=20, enemy_attack=0)
    state.hand = [SLICE.key]
    state.shivs = 1
    sliced = step(state, PlayCard(0))
    assert sliced.enemy_hp == 17  # Slice also gains its own Shiv-held bonus.
    shivved = step(sliced, UseShiv())
    assert shivved.enemy_hp == 15
    assert state.enemy_hp == 20


def test_wrist_blade_stacks_when_equipped_twice():
    state = new_game(deck=(), cards=CARDS, relics=(WRIST_BLADE, WRIST_BLADE),
                     enemy_hp=20, enemy_attack=0)
    state.hand = [SLICE.key]
    assert step(state, PlayCard(0)).enemy_hp == 17


def test_wrist_blade_registered_and_encodes_attack_cost_condition():
    assert RELICS[WRIST_BLADE.key] is WRIST_BLADE
    token = next(token for token in mechanic_tokens(WRIST_BLADE) if token.effect_type)
    assert token.effect_type == EffectType.GAIN_ZERO_COST_ATTACK_DAMAGE_BONUS
    assert token.resource == Resource.CARD_COST
    assert token.card_kind == CardKind.ATTACK
    assert token.amount == math.log1p(1)


def test_wrist_blade_boosts_streamline_discounted_to_zero_cost():
    state = new_game(deck=(), cards=CARDS, relics=(WRIST_BLADE,),
                     enemy_hp=20, enemy_attack=0)
    state.hand = [STREAMLINE.key]
    state.energy = 0
    state.active_powers = ["active-a", "active-b"]
    played = step(state, PlayCard(0))
    assert played.energy == 0
    assert played.enemy_hp == 16  # Streamline's 3 damage plus Wrist Blade's 1.
