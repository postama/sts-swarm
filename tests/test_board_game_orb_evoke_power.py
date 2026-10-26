import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING
from spire_rl.game.content.board_game.powers import ORB_EVOKE, POWERS


def test_orb_evoke_power_stacks_and_modifies_evoke_only():
    assert POWERS[ORB_EVOKE.key] is ORB_EVOKE
    apply = CardDefinition("apply", 0, (
        Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=ORB_EVOKE),))
    state = new_game(deck=(apply.key,), cards={apply.key: apply}, hand_size=1,
                     orb_slots=1, enemy_attack=0)
    state.orbs = [LIGHTNING]
    boosted = step(state, PlayCard(0))
    assert boosted.power_stacks[ORB_EVOKE.key] == 2
    assert boosted.orb_evoke_bonus == 2
    assert boosted.orb_passive_bonus == 0
    channel = CardDefinition("channel", 0, (
        Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=FROST),))
    boosted.cards[channel.key] = channel
    boosted.hand = [channel.key]
    after = step(boosted, PlayCard(0))
    assert after.enemy_hp == state.enemy_hp - 4
    assert after.orbs == [FROST]


def test_orb_evoke_power_encodes_evoke_modifier():
    tokens = mechanic_tokens(ORB_EVOKE)
    assert tokens[1].entity_type == 6
    assert any(token.effect_type == EffectType.GAIN_ORB_EVOKE_BONUS for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(ORB_EVOKE).shape == (16,)


def test_orb_evoke_power_caps_stacks_and_encodes_its_cap():
    almost = CardDefinition("almost-cap", 0, (
        Effect(EffectType.APPLY_POWER, 998, Target.SELF, power=ORB_EVOKE),))
    excess = CardDefinition("over-cap", 0, (
        Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=ORB_EVOKE),))
    state = new_game(deck=(), cards={card.key: card for card in (almost, excess)},
                     enemy_attack=0)
    state.hand = [almost.key, excess.key]

    almost_capped = step(state, PlayCard(0))
    capped = step(almost_capped, PlayCard(0))

    assert capped.power_stacks[ORB_EVOKE.key] == 999
    assert capped.orb_evoke_bonus == 999
    assert any(token.kind == 29 and token.amount == pytest.approx(math.log1p(999))
               for token in mechanic_tokens(ORB_EVOKE))
