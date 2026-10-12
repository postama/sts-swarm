from spire_rl.game import (CardDefinition, ChooseCardOption, Effect, EffectType,
                           PlayCard, Target, new_game, step)
from spire_rl.game.content.board_game.cards import (CARDS, IRON_WAVE,
                                                    IRON_WAVE_SHIELD,
                                                    IRON_WAVE_SPEAR)


def test_base_iron_wave_deals_damage_and_grants_block():
    state = new_game(deck=(IRON_WAVE.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert IRON_WAVE.cost == 1
    assert (result.enemy_hp, result.block, result.energy) == (29, 1, 2)


def test_iron_wave_spear_option_scales_damage_and_block():
    assert CARDS[IRON_WAVE_SPEAR.key] is IRON_WAVE_SPEAR
    choice = CardDefinition("iron_wave_spear_fixture", 0, (
        Effect(EffectType.CHOOSE_CARD_OPTION, 0, Target.SELF,
               options=(IRON_WAVE_SPEAR,)),
    ))
    state = new_game(deck=(), cards={choice.key: choice}, enemy_hp=10)
    state.hand = [choice.key]
    state.player_strength = 2
    state.player_dexterity = 2
    result = step(step(state, PlayCard(0)), ChooseCardOption(0))
    assert (result.enemy_hp, result.block) == (6, 3)


def test_iron_wave_shield_option_scales_damage_and_block():
    assert CARDS[IRON_WAVE_SHIELD.key] is IRON_WAVE_SHIELD
    choice = CardDefinition("iron_wave_shield_fixture", 0, (
        Effect(EffectType.CHOOSE_CARD_OPTION, 0, Target.SELF,
               options=(IRON_WAVE_SHIELD,)),
    ))
    state = new_game(deck=(), cards={choice.key: choice}, enemy_hp=10)
    state.hand = [choice.key]
    state.player_strength = 2
    state.player_dexterity = 2
    result = step(step(state, PlayCard(0)), ChooseCardOption(0))
    assert (result.enemy_hp, result.block) == (7, 4)
