from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, RAINBOW
from spire_rl.game.content.board_game.orbs import DARK, FROST, LIGHTNING


def test_rainbow_channels_three_orbs_in_order_and_exhausts():
    state = new_game(deck=(RAINBOW.key,), cards=CARDS, hand_size=1,
                     enemy_attack=0)
    played = step(state, PlayCard(0))
    assert played.orbs == [LIGHTNING, FROST, DARK]
    assert played.energy == state.energy - 2
    assert played.exhaust_pile == [RAINBOW.key]


def test_upgraded_rainbow_keeps_card_for_reuse():
    upgraded = RAINBOW.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1,
                     enemy_attack=0)
    played = step(state, PlayCard(0))
    assert played.orbs == [LIGHTNING, FROST, DARK]
    assert played.discard_pile == [upgraded.key]
    assert played.exhaust_pile == []


def test_rainbow_encoding_preserves_three_sequential_channels():
    for card in (RAINBOW, RAINBOW.upgraded()):
        assert [effect.orb for effect in card.effects] == [LIGHTNING, FROST, DARK]
        assert sum(token.effect_type == EffectType.CHANNEL_ORB
                   for token in mechanic_tokens(card)) == 3


def test_rainbow_full_row_evokes_each_old_orb_in_order():
    state = new_game(deck=(RAINBOW.key,), cards=CARDS, hand_size=1,
                     orb_slots=3, enemy_attack=0)
    state.orbs = [LIGHTNING, FROST, DARK]

    result = step(state, PlayCard(0))

    assert result.orbs == [LIGHTNING, FROST, DARK]
    assert result.enemy_hp == state.enemy_hp - 5
    assert result.block == state.block + 1
