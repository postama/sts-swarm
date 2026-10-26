import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, PlayCard, Resource, new_game, step
from spire_rl.game.actions import UsePotion
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.potions import POTIONS, STEROID_POTION
from spire_rl.game.definitions import EffectType


def test_steroid_potion_grants_one_strength_for_this_turn():
    state = new_game(potions=(STEROID_POTION,))
    boosted = step(state, UsePotion(0))
    assert (boosted.player_strength, boosted.temporary_strength, boosted.potions) == (1, 1, [])
    expired = step(boosted, EndTurn())
    assert (expired.player_strength, expired.temporary_strength) == (0, 0)


def test_steroid_potion_strength_caps_and_adds_to_attack_damage():
    assert POTIONS[STEROID_POTION.key] is STEROID_POTION
    state = new_game(deck=(), cards=CARDS, potions=(STEROID_POTION,),
                     enemy_hp=20, enemy_attack=0)
    state.hand = ["BGStrike_R"]
    state.player_strength = 7
    boosted = step(state, UsePotion(0))
    assert (boosted.player_strength, boosted.temporary_strength) == (8, 1)
    attacked = step(boosted, PlayCard(0))
    assert attacked.enemy_hp == 11
    assert any(token.effect_type == EffectType.GAIN_TEMP_STRENGTH
               and token.resource == Resource.PLAYER_STRENGTH
               and token.amount == math.log1p(1)
               for token in mechanic_tokens(STEROID_POTION))
