import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, PlayCard, PowerDefinition, Resource,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, FEED
from spire_rl.game.content.board_game.enemies import SLIME_BOSS_VARIANTS


@pytest.mark.parametrize("card,strength", ((FEED, 1), (FEED.upgrade, 2)))
def test_feed_kill_awards_source_strength_and_exhausts(card, strength):
    state = new_game(deck=(), cards={card.key: card},
                     enemy_hp=3, enemy_attack=0)
    state.hand = [card.key]
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.player_strength) == (0, strength)
    assert played.exhaust_pile == [card.key]
    assert played.energy == state.energy - 1


def test_feed_requires_unblocked_lethal_damage():
    for hp, block in ((4, 0), (3, 1)):
        state = new_game(deck=(), cards={FEED.key: FEED},
                         enemy_hp=hp, enemy_attack=0)
        state.hand = [FEED.key]
        state.enemy_block = block
        played = step(state, PlayCard(0))
        assert played.player_strength == 0


def test_feed_does_not_reward_killing_a_minion():
    minion = PowerDefinition("test-minion", (), is_minion=True)
    state = new_game(deck=(), cards={FEED.key: FEED},
                     enemy_hp=3, enemy_attack=0)
    state.hand = [FEED.key]
    state.enemy_power_stacks[minion.key] = 1
    state.enemy_power_definitions[minion.key] = minion
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.player_strength) == (0, 0)


def test_feed_uses_strength_for_lethal_damage_and_not_for_pending_split():
    state = new_game(deck=(), cards={FEED.key: FEED}, enemy_hp=5)
    state.hand = [FEED.key]
    state.player_strength = 2
    lethal = step(state, PlayCard(0))
    assert (lethal.enemy_hp, lethal.player_strength) == (0, 3)

    state = new_game(deck=(), cards={FEED.key: FEED},
                     enemy=SLIME_BOSS_VARIANTS[0])
    state.enemy_hp = 3
    state.hand = [FEED.key]
    splitting = step(state, PlayCard(0))
    assert splitting.enemy_pending_lethal_move
    assert (splitting.enemy_hp, splitting.player_strength) == (0, 0)


def test_feed_card_is_registered_and_encodes_reward_condition():
    assert CARDS[FEED.key] is FEED
    assert CARDS[FEED.upgrade.key] is FEED.upgrade
    assert (FEED.cost, FEED.upgrade.cost) == (1, 1)
    tokens = mechanic_tokens(FEED)
    assert any(t.effect_type == EffectType.GAIN_STRENGTH and
               t.resource == Resource.PLAYER_STRENGTH and t.enemy_defeat_condition
               for t in tokens)
    assert any(t.kind == 64 and t.resource == Resource.ENEMY_HP for t in tokens)
    assert any(t.kind == 65 for t in tokens)
