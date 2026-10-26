from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, CONSUME, DUALCAST
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING


def test_consume_boosts_each_evoke_and_upgrade_reduces_cost():
    assert CARDS["BGConsume"] is CONSUME
    assert CARDS["BGConsume+"] is CONSUME.upgrade
    for card in (CONSUME, CONSUME.upgrade):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                         enemy_attack=0)
        state.orbs = [LIGHTNING, FROST]
        boosted = step(state, PlayCard(0))
        assert boosted.orb_evoke_bonus == 1
        assert boosted.power_stacks == {"BGOrbEvokePower": 1}
        assert boosted.orb_passive_bonus == 0
        assert boosted.active_powers == [card.key]
        assert boosted.energy == state.energy - card.cost
        boosted.hand = [DUALCAST.key]
        after = step(boosted, PlayCard(0, 0))
        assert after.enemy_hp == state.enemy_hp - 6
        assert after.orbs == [FROST]


def test_consume_encodes_evoke_bonus_distinctly():
    assert any(token.effect_type == EffectType.GAIN_ORB_EVOKE_BONUS
               for token in mechanic_tokens(CONSUME))


def test_consume_boosts_frost_evoke_but_not_passive_block():
    card = CONSUME.upgraded()
    state = new_game(deck=(), cards=CARDS, enemy_attack=2)
    state.hand = [card.key, card.key]
    state.orbs = [FROST]

    once = step(state, PlayCard(0))
    twice = step(once, PlayCard(0))
    assert twice.orb_evoke_bonus == 2
    assert twice.orb_passive_bonus == 0
    after_passive = step(twice, EndTurn())
    assert after_passive.player_hp == twice.player_hp - 1

    twice.hand = [DUALCAST.key]
    evoked = step(twice, PlayCard(0, orb_index=0))
    assert evoked.block == 6
    assert evoked.orbs == []
