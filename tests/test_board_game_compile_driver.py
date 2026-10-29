from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, COMPILE_DRIVER
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING


def test_compile_driver_damages_then_draws_per_distinct_orb_type():
    for card, damage in ((COMPILE_DRIVER, 1), (COMPILE_DRIVER.upgraded(), 2)):
        state = new_game(deck=(card.key, "BGInjury"), cards=CARDS, hand_size=2,
                         orb_slots=3)
        state.hand = [card.key]
        state.orbs = [FROST, LIGHTNING, FROST]
        state.draw_pile = ["BGInjury"] * 3
        result = step(state, PlayCard(0))
        assert result.enemy_hp == state.enemy_hp - damage
        assert result.hand == ["BGInjury", "BGInjury"]
        assert result.draw_pile == ["BGInjury"]
        assert result.energy == state.energy - 1


def test_compile_driver_without_orbs_does_not_draw():
    state = new_game(deck=(COMPILE_DRIVER.key, "BGInjury"), cards=CARDS,
                     hand_size=2)
    state.hand = [COMPILE_DRIVER.key]
    state.draw_pile = ["BGInjury"]
    result = step(state, PlayCard(0))
    assert result.enemy_hp == state.enemy_hp - 1
    assert result.hand == []
    assert result.draw_pile == ["BGInjury"]


def test_compile_driver_draws_for_orb_types_when_attack_is_blocked():
    state = new_game(deck=(COMPILE_DRIVER.key, "BGInjury"), cards=CARDS,
                     hand_size=2, orb_slots=3)
    state.hand = [COMPILE_DRIVER.key]
    state.draw_pile = ["BGInjury"] * 3
    state.orbs = [FROST, LIGHTNING, FROST]
    state.enemy_block = 2
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_block) == (state.enemy_hp, 1)
    assert result.hand == ["BGInjury", "BGInjury"]


def test_compile_driver_encoder_keeps_damage_before_orb_type_draw():
    for card in (COMPILE_DRIVER, COMPILE_DRIVER.upgraded()):
        effects = [t for t in mechanic_tokens(card) if t.effect_type]
        assert [t.effect_type for t in effects] == [
            EffectType.DEAL_DAMAGE, EffectType.DRAW_PER_ORB_TYPE]
        assert effects[1].resource == Resource.ORBS_IN_PLAY
