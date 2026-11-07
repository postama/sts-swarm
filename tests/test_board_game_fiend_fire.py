from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, FIEND_FIRE
from spire_rl.game.content.board_game.powers import DARK_EMBRACE


def test_fiend_fire_exhausts_other_cards_and_hits_once_per_card():
    for card, damage in ((FIEND_FIRE, 2), (FIEND_FIRE.upgraded(), 4)):
        state = new_game(deck=(card.key, "BGSentinel", "BGInjury"),
                         cards=CARDS, hand_size=3)
        state.hand = [card.key, "BGSentinel", "BGInjury"]
        result = step(state, PlayCard(0))
        assert result.enemy_hp == state.enemy_hp - damage
        assert result.exhaust_pile == ["BGSentinel", "BGInjury", card.key]
        assert result.energy == state.energy - 2 + 2
        assert result.hand == []


def test_fiend_fire_without_other_cards_deals_no_damage():
    state = new_game(deck=(FIEND_FIRE.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.enemy_hp == state.enemy_hp
    assert result.exhaust_pile == [FIEND_FIRE.key]


def test_fiend_fire_snapshot_excludes_dark_embrace_replacement_draws():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [FIEND_FIRE.key, "BGInjury", "BGInjury"]
    state.draw_pile = ["BGStrike_R", "BGStrike_R"]
    state.player_power_definitions[DARK_EMBRACE.key] = DARK_EMBRACE
    state.power_stacks[DARK_EMBRACE.key] = 1
    played = step(state, PlayCard(0))
    assert played.enemy_hp == 8
    assert played.hand == ["BGStrike_R", "BGStrike_R"]
    assert played.exhaust_pile == ["BGInjury", "BGInjury", FIEND_FIRE.key]


def test_fiend_fire_encoder_links_hand_exhaust_to_repeated_damage():
    for card in (FIEND_FIRE, FIEND_FIRE.upgraded()):
        tokens = mechanic_tokens(card)
        effects = [token for token in tokens if token.effect_type]
        assert [token.effect_type for token in effects] == [
            EffectType.EXHAUST_HAND, EffectType.DEAL_DAMAGE_PER_HAND_EXHAUSTED]
        assert effects[1].resource == Resource.HAND_CARDS_EXHAUSTED
        assert effects[1].snapshot_before_effects == 1
        assert any(token.kind == 7 for token in tokens)  # Fiend Fire itself exhausts.
