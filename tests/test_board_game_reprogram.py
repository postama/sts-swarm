from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, REPROGRAM
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING


def test_reprogram_grants_strength_and_removes_orbs_without_evoking():
    for card, cost in ((REPROGRAM, 1), (REPROGRAM.upgraded(), 0)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1)
        state.hand = [card.key]
        state.orbs = [LIGHTNING, FROST]
        result = step(state, PlayCard(0))
        assert result.player_strength == state.player_strength + 1
        assert result.orbs == []
        assert result.enemy_hp == state.enemy_hp
        assert result.block == state.block
        assert result.energy == state.energy - cost


def test_reprogram_encoder_preserves_effect_order_and_upgrade_cost():
    for card, cost in ((REPROGRAM, 1), (REPROGRAM.upgraded(), 0)):
        assert CARDS[card.key] is card
        assert card.cost == cost
        effects = [t.effect_type for t in mechanic_tokens(card) if t.effect_type]
        assert effects == [EffectType.GAIN_STRENGTH, EffectType.REMOVE_ALL_ORBS]


def test_reprogram_still_removes_orbs_at_strength_cap():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [REPROGRAM.key]
    state.player_strength = 8
    state.orbs = [LIGHTNING, FROST]

    result = step(state, PlayCard(0))

    assert result.player_strength == 8
    assert result.orbs == []
    assert result.enemy_hp == state.enemy_hp
    assert result.block == state.block
