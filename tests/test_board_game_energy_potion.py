import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import PlayCard, Resource, UsePotion, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, PROTECT
from spire_rl.game.content.board_game.potions import ENERGY_POTION, POTIONS
from spire_rl.game.definitions import EffectType, Target


def test_energy_potion_is_consumed_and_applies_its_effect():
    state = new_game(potions=(ENERGY_POTION,))
    result = step(state, UsePotion(0))
    assert result.energy == 5
    assert result.potions == []


def test_energy_potion_pays_for_card_and_encodes_two_energy():
    assert POTIONS[ENERGY_POTION.key] is ENERGY_POTION
    state = new_game(deck=(), cards=CARDS, potions=(ENERGY_POTION,),
                     enemy_attack=0)
    state.hand = [PROTECT.key]
    state.energy = 0
    assert PlayCard(0) not in legal_actions(state)
    gained = step(state, UsePotion(0))
    assert gained.energy == 2
    assert PlayCard(0) in legal_actions(gained)
    played = step(gained, PlayCard(0))
    assert (played.energy, played.block) == (0, 3)

    assert any(token.effect_type == EffectType.GAIN_ENERGY
               and token.target == Target.SELF
               and token.resource == Resource.ENERGY
               and token.amount == math.log1p(2)
               for token in mechanic_tokens(ENERGY_POTION))
