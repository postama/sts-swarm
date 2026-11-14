import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EnemyDefinition, PlayCard, Stance, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, TANTRUM


@pytest.mark.parametrize(("card", "strength", "damage"), (
    (TANTRUM, 0, 2),
    (TANTRUM.upgraded(), 0, 2),
    (TANTRUM, 1, 3),
    (TANTRUM.upgraded(), 1, 4),
))
def test_tantrum_hits_before_entering_wrath_then_rebounds(card, strength, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [card.key]
    state.player_strength = strength
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.stance, played.draw_pile,
            played.energy) == (10 - damage, Stance.WRATH, [card.key], 2)


def test_tantrum_damages_with_existing_wrath_before_reentering_it():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [TANTRUM.upgraded().key]
    state.stance = Stance.WRATH
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.stance) == (6, Stance.WRATH)


def test_tantrum_variants_encode_separate_hits_before_stance_and_rebound():
    for card, hits in ((TANTRUM, 1), (TANTRUM.upgraded(), 2)):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        effects = [token.effect_type for token in tokens if token.kind == 5]
        assert effects == [EffectType.DEAL_DAMAGE] * hits + [EffectType.CHANGE_STANCE]
        assert any(token.kind == 5 and token.effect_type == EffectType.CHANGE_STANCE
                   and token.stance == Stance.WRATH for token in tokens)
        assert any(token.kind == 26 for token in tokens)


def test_upgraded_tantrum_hits_one_chosen_enemy_twice_before_wrath():
    state = new_game(deck=(), cards=CARDS, enemies=(
        EnemyDefinition("first", 10, 0), EnemyDefinition("second", 10, 0)))
    state.hand = [TANTRUM.upgraded().key]
    state.enemy_members[1].block = 1

    played = step(state, PlayCard(0, enemy_index=1))

    assert [(enemy.hp, enemy.block) for enemy in played.enemy_members] == [
        (10, 0), (9, 0)]
    assert played.stance == Stance.WRATH
    assert played.draw_pile == [TANTRUM.upgraded().key]
