from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Target, new_game, step)
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING


def test_passive_bonus_changes_lightning_damage_and_frost_block_only_at_end_turn():
    power = CardDefinition("passive_bonus", 0, (
        Effect(EffectType.GAIN_ORB_PASSIVE_BONUS, 1, Target.SELF),), power=True)
    state = new_game(deck=(power.key,), cards={power.key: power}, hand_size=1,
                     enemy_attack=3)
    state.orbs = [LIGHTNING, FROST]
    boosted = step(state, PlayCard(0))
    assert boosted.orb_passive_bonus == 1
    assert boosted.orb_evoke_bonus == 0
    after = step(boosted, EndTurn())
    assert after.enemy_hp == state.enemy_hp - 2
    assert after.player_hp == state.player_hp - 1
    assert state.orb_passive_bonus == 0


def test_evoke_bonus_changes_evoke_without_changing_passive():
    power = CardDefinition("evoke_bonus", 0, (
        Effect(EffectType.GAIN_ORB_EVOKE_BONUS, 1, Target.SELF),), power=True)
    state = new_game(deck=(power.key,), cards={power.key: power}, hand_size=1,
                     enemy_attack=0, orb_slots=2)
    state.orbs = [LIGHTNING, FROST]
    boosted = step(state, PlayCard(0))
    channel = CardDefinition("channel", 0, (Effect(EffectType.CHANNEL_ORB, 1, Target.SELF,
                                                orb=LIGHTNING),))
    boosted.cards[channel.key] = channel
    boosted.hand = [channel.key]
    after = step(boosted, PlayCard(0))
    assert after.enemy_hp == state.enemy_hp - 3
    assert after.orbs == [FROST, LIGHTNING]
    assert after.orb_passive_bonus == 0


def test_orb_bonuses_are_encoded_as_distinct_magnitudes():
    passive = CardDefinition("passive", 0, (
        Effect(EffectType.GAIN_ORB_PASSIVE_BONUS, 2, Target.SELF),))
    evoke = CardDefinition("evoke", 0, (
        Effect(EffectType.GAIN_ORB_EVOKE_BONUS, 2, Target.SELF),))
    assert mechanic_tokens(passive) != mechanic_tokens(evoke)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)([passive, evoke]).shape == (2, 16)
