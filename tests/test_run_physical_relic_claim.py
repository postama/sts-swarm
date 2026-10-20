"""Obtained relics leave physical reward decks, including one-shot relics."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, RelicDefinition, Resource, equip_relic, new_run
from spire_rl.game.neow import NEOW_DAILY_HEIRLOOM


def test_persistent_relic_leaves_normal_reward_deck_when_equipped():
    persistent = RelicDefinition("persistent relic", ())
    other = RelicDefinition("other relic", ())
    state = new_run((), {}, player_hp=10,
                    relic_deck=(persistent.key, other.key),
                    relic_catalog={persistent.key: persistent, other.key: other})
    acquired = equip_relic(state, persistent)
    assert acquired.relics == (persistent,)
    assert acquired.relic_deck == (other.key,)
    assert state.relic_deck == (persistent.key, other.key)


def test_consumed_boss_relic_does_not_return_to_the_physical_deck():
    one_shot = RelicDefinition("one-shot boss relic", (), consumed_on_equip=True)
    other = RelicDefinition("other boss relic", ())
    state = new_run((), {}, player_hp=10,
                    boss_relic_deck=(one_shot.key, other.key),
                    relic_catalog={one_shot.key: one_shot, other.key: other})
    acquired = equip_relic(state, one_shot)
    assert acquired.relics == ()
    assert acquired.boss_relic_deck == (other.key,)
    assert state.boss_relic_deck == (one_shot.key, other.key)


def test_heirloom_boss_relic_gain_exposes_physical_deck_and_owned_relics():
    tokens = mechanic_tokens(NEOW_DAILY_HEIRLOOM)
    assert any(token.kind == 273
               and token.resource == Resource.BOSS_RELIC_REWARD_DECK
               for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_BOSS_RELIC
               and token.resource == Resource.OWNED_RELICS
               for token in tokens)
