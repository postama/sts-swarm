from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EnemyDefinition, EffectType, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, DOOM_AND_GLOOM
from spire_rl.game.content.board_game.orbs import DARK, FROST


def test_doom_and_gloom_deals_area_attack_damage_before_dark_channel():
    assert CARDS["BGDoomAndGloom"] is DOOM_AND_GLOOM
    assert CARDS["BGDoomAndGloom+"] is DOOM_AND_GLOOM.upgrade
    for card, base_damage in ((DOOM_AND_GLOOM, 2), (DOOM_AND_GLOOM.upgrade, 3)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                         enemy_attack=0)
        state.player_strength = 1
        result = step(state, PlayCard(0))
        assert result.enemy_hp == state.enemy_hp - base_damage - 1
        assert result.orbs == [DARK]
        assert result.energy == state.energy - 2


def test_doom_and_gloom_encodes_area_damage_then_dark_channel():
    tokens = mechanic_tokens(DOOM_AND_GLOOM)
    assert tokens[3].effect_type == EffectType.DEAL_DAMAGE
    assert tokens[3].target == Target.ALL_ENEMIES
    assert tokens[4].effect_type == EffectType.CHANNEL_ORB
    assert any(token.bonus_per_power_played > 0 for token in tokens)


def test_doom_and_gloom_hits_each_enemy_then_evokes_full_orb_row():
    enemies = (EnemyDefinition("doom-first", 5, 0),
               EnemyDefinition("doom-second", 5, 0))
    state = new_game(deck=(), cards=CARDS, enemies=enemies, orb_slots=1,
                     enemy_attack=0)
    state.hand = [DOOM_AND_GLOOM.key]
    state.enemy_members[1].block = 2
    state.orbs = [FROST]

    result = step(state, PlayCard(0))

    assert [(enemy.hp, enemy.block) for enemy in result.enemy_members] == [
        (3, 0), (5, 0)]
    assert result.block == state.block + 1
    assert result.orbs == [DARK]
