from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, DARKNESS
from spire_rl.game.content.board_game.orbs import DARK


def test_darkness_and_upgrade_channel_dark_at_source_cost():
    assert CARDS["BGDarkness"] is DARKNESS
    assert CARDS["BGDarkness+"] is DARKNESS.upgrade
    for card in (DARKNESS, DARKNESS.upgrade):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                         enemy_attack=0)
        result = step(state, PlayCard(0))
        assert result.orbs == [DARK]
        assert result.energy == state.energy - card.cost


def test_darkness_respects_three_dark_orb_empty_slot_cap():
    state = new_game(deck=(DARKNESS.key,), cards=CARDS, hand_size=1,
                     orb_slots=4, enemy_attack=0)
    state.orbs = [DARK, DARK, DARK]
    result = step(state, PlayCard(0))
    assert result.orbs == state.orbs
    assert result.enemy_hp == state.enemy_hp


def test_darkness_at_dark_cap_evokes_when_all_slots_are_full():
    state = new_game(deck=(DARKNESS.key,), cards=CARDS, hand_size=1,
                     orb_slots=3, enemy_attack=0)
    state.orbs = [DARK, DARK, DARK]
    state.powers_played_this_combat = 2

    result = step(state, PlayCard(0))

    assert result.orbs == [DARK, DARK, DARK]
    assert result.enemy_hp == state.enemy_hp - 5
    assert result.energy == state.energy - DARKNESS.cost


def test_darkness_encoder_contains_dark_orb_cap_and_history_bonus():
    tokens = mechanic_tokens(DARKNESS)
    assert any(token.effect_type == EffectType.CHANNEL_ORB for token in tokens)
    assert any(token.kind == 19 for token in tokens)
    assert any(token.bonus_per_power_played > 0 for token in tokens)
