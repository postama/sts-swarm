from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, Target, UsePotion, new_game, step
from spire_rl.game.content.board_game.cards import STRIKE_RED
from spire_rl.game.content.board_game.potions import ANCIENT_POTION, POTIONS


def test_ancient_potion_removes_player_weak_and_vulnerable():
    state = new_game(potions=(ANCIENT_POTION,))
    state.player_weak = 2
    state.player_vulnerable = 1
    result = step(state, UsePotion(0))
    assert (result.player_weak, result.player_vulnerable, result.potions) == (0, 0, [])


def test_ancient_potion_restores_attack_and_incoming_damage_without_immunity():
    attack = STRIKE_RED.upgrade
    state = new_game(deck=(attack.key,), cards={attack.key: attack},
                     hand_size=1, potions=(ANCIENT_POTION,), enemy_attack=2)
    state.player_hp = 10
    state.player_weak = 2
    state.player_vulnerable = 1

    cleared = step(state, UsePotion(0))
    hit = step(cleared, PlayCard(0))
    assert hit.enemy_hp == state.enemy_hp - 2
    after = step(hit, EndTurn())
    assert after.player_hp == 8


def test_ancient_potion_encodes_both_status_removals():
    assert POTIONS[ANCIENT_POTION.key] is ANCIENT_POTION
    effects = [(token.effect_type, token.target) for token in mechanic_tokens(ANCIENT_POTION)
               if token.effect_type in (EffectType.CLEAR_WEAK,
                                        EffectType.CLEAR_VULNERABLE)]
    assert effects == [(EffectType.CLEAR_WEAK, Target.PLAYER),
                       (EffectType.CLEAR_VULNERABLE, Target.PLAYER)]
