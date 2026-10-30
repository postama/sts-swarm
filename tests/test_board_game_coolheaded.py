from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, COOLHEADED
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING


def test_coolheaded_upgrade_draws_after_channeling_frost():
    assert CARDS["BGCoolheaded"] is COOLHEADED
    assert CARDS["BGCoolheaded+"] is COOLHEADED.upgrade
    for card, draws in ((COOLHEADED, 0), (COOLHEADED.upgrade, 1)):
        state = new_game(deck=(card.key, "BGStrike_B"), cards=CARDS,
                         hand_size=1, seed=1, enemy_attack=0)
        state.hand = [card.key]
        state.draw_pile = ["BGStrike_B"]
        state.discard_pile = []
        result = step(state, PlayCard(0))
        assert result.orbs == [FROST]
        assert result.hand == (["BGStrike_B"] if draws else [])


def test_coolheaded_upgrade_encodes_draw_after_channel():
    effects = [token.effect_type for token in mechanic_tokens(COOLHEADED.upgrade)
               if token.effect_type]
    assert effects.index(EffectType.CHANNEL_ORB) < effects.index(EffectType.DRAW_CARDS)


def test_upgraded_coolheaded_evokes_oldest_orb_before_drawing_when_full():
    state = new_game(deck=(COOLHEADED.upgrade.key, "BGStrike_B"), cards=CARDS,
                     hand_size=1, orb_slots=2, enemy_attack=0)
    state.hand = [COOLHEADED.upgrade.key]
    state.draw_pile = ["BGStrike_B"]
    state.orbs = [FROST, LIGHTNING]

    result = step(state, PlayCard(0))

    assert result.block == state.block + 1
    assert result.orbs == [LIGHTNING, FROST]
    assert result.hand == ["BGStrike_B"]
    assert result.energy == state.energy - 1
