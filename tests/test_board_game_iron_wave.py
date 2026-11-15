from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseCardOption, Effect, EffectType,
                           EnemyDefinition, PlayCard, Target, legal_actions,
                           new_game, step)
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


def test_iron_wave_spear_option_encodes_damage_then_block():
    assert not IRON_WAVE_SPEAR.playable
    assert [(effect.type, effect.amount, effect.target)
            for effect in IRON_WAVE_SPEAR.effects] == [
                (EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
                (EffectType.GAIN_BLOCK, 1, Target.SELF),
            ]
    tokens = mechanic_tokens(IRON_WAVE_SPEAR)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_BLOCK for token in tokens)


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


def test_iron_wave_shield_option_encodes_damage_then_block():
    assert not IRON_WAVE_SHIELD.playable
    assert [(effect.type, effect.amount, effect.target)
            for effect in IRON_WAVE_SHIELD.effects] == [
                (EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
                (EffectType.GAIN_BLOCK, 2, Target.SELF),
            ]
    tokens = mechanic_tokens(IRON_WAVE_SHIELD)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_BLOCK for token in tokens)


def test_upgraded_iron_wave_offers_spear_and_shield():
    upgraded = IRON_WAVE.upgraded()
    assert CARDS[upgraded.key] is upgraded
    assert upgraded.is_attack
    assert upgraded.effects[0].options == (IRON_WAVE_SPEAR, IRON_WAVE_SHIELD)
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1,
                     enemy_hp=10)
    state.player_strength = 1
    state.player_dexterity = 1
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (ChooseCardOption(0), ChooseCardOption(1))
    spear = step(pending, ChooseCardOption(0))
    shield = step(pending, ChooseCardOption(1))
    assert (spear.enemy_hp, spear.block) == (7, 2)
    assert (shield.enemy_hp, shield.block) == (8, 3)
    assert sum(token.kind == 116 for token in mechanic_tokens(upgraded)) == 2
    assert sum(token.kind == 121 for token in mechanic_tokens(upgraded)) == 2
    assert SemanticEntityEncoder()(upgraded).shape == (64,)


def test_upgraded_iron_wave_options_keep_the_original_enemy_target():
    upgraded = IRON_WAVE.upgraded()
    state = new_game(deck=(), cards=CARDS, enemies=(
        EnemyDefinition("first", 10, 0), EnemyDefinition("second", 10, 0)))
    state.hand = [upgraded.key]
    pending = step(state, PlayCard(0, enemy_index=1))
    spear = step(pending, ChooseCardOption(0))
    shield = step(pending, ChooseCardOption(1))
    assert [enemy.hp for enemy in spear.enemy_members] == [10, 8]
    assert [enemy.hp for enemy in shield.enemy_members] == [10, 9]
    assert (spear.block, shield.block) == (1, 2)
