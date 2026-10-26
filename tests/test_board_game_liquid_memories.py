from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, PlayCard, Resource, Target,
                           UsePotion, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, MASTERFUL_STAB
from spire_rl.game.content.board_game.potions import LIQUID_MEMORIES, POTIONS
from spire_rl.game.engine import _resolve


def test_liquid_memories_returns_chosen_card_at_zero_cost():
    state = new_game(deck=(), cards=CARDS, potions=(LIQUID_MEMORIES,),
                     enemy_hp=10, enemy_attack=0)
    state.discard_pile = ["BGStrike_R", MASTERFUL_STAB.key]
    _resolve(state, Effect(EffectType.LOSE_HP, 1, Target.SELF))
    state.energy = 0
    action = UsePotion(0, discard_index=1)
    assert action in legal_actions(state)
    assert UsePotion(0, discard_index=0) in legal_actions(state)
    returned = step(state, action)
    assert returned.hand == [MASTERFUL_STAB.key]
    assert returned.discard_pile == ["BGStrike_R"]
    assert returned.free_hand_indices == {0}
    assert returned.potions == []
    assert PlayCard(0) in legal_actions(returned)
    played = step(returned, PlayCard(0))
    assert (played.energy, played.enemy_hp) == (0, 8)


def test_liquid_memories_registered_and_encodes_free_discard_return():
    assert POTIONS[LIQUID_MEMORIES.key] is LIQUID_MEMORIES
    token = next(token for token in mechanic_tokens(LIQUID_MEMORIES)
                 if token.effect_type == EffectType.MOVE_CHOSEN_DISCARD_TO_HAND)
    assert token.resource == Resource.DISCARD_PILE_CARDS
    assert token.moved_card_cost_zero == 1
