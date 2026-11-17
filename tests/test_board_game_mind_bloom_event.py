"""Mind Bloom's four source choices, including its event boss reward."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind, RunRegion,
                           available_event_options, begin_combat,
                           choose_event_option, enter_room, finish_combat,
                           new_run, start_event)
from spire_rl.game.content.board_game.cards import (DEFEND_RED, INJURY,
                                                      STRIKE_RED)
from spire_rl.game.content.board_game.encounters import (HEXAGHOST, SLIME_BOSS,
                                                          THE_GUARDIAN)
from spire_rl.game.content.board_game.events import EVENTS, MIND_BLOOM
from spire_rl.game.content.board_game.relics import ANCHOR, OMAMORI


def _started(*, hp=5, deck=(STRIKE_RED.key, DEFEND_RED.key), relics=(), seed=0,
             block=0):
    return start_event(enter_room(new_run(
        deck, {card.key: card for card in (STRIKE_RED, DEFEND_RED)},
        player_hp=hp, player_max_hp=10, player_block=block, relics=relics,
        region=RunRegion.BEYOND, event_seed=seed,
        curse_deck=(INJURY.key,), relic_deck=(ANCHOR.key,),
        relic_catalog={ANCHOR.key: ANCHOR}), RoomKind.EVENT), MIND_BLOOM)


def test_awake_upgrades_two_chosen_cards_and_loses_three_hp():
    started = _started(block=2)
    assert available_event_options(started) == (
        "war", "awake", "rich", "healthy")
    awake = choose_event_option(started, "awake", upgrade_card_indices=(0, 1))
    assert awake.deck == (STRIKE_RED.upgrade.key, DEFEND_RED.upgrade.key)
    assert awake.player_hp == 2 and awake.player_block == 2
    assert awake.event_resolved
    assert "awake" not in available_event_options(_started(deck=(STRIKE_RED.key,)))


def test_rich_grants_five_gold_and_healthy_heals_before_curse():
    rich = choose_event_option(_started(), "rich")
    assert rich.gold == 5 and rich.player_hp == 5 and rich.deck == (
        STRIKE_RED.key, DEFEND_RED.key)
    healthy = choose_event_option(_started(), "healthy")
    assert healthy.player_hp == 10
    assert healthy.deck == (STRIKE_RED.key, DEFEND_RED.key, INJURY.key)
    protected = choose_event_option(_started(relics=(OMAMORI,)), "healthy")
    assert protected.player_hp == 10
    assert protected.deck == (STRIKE_RED.key, DEFEND_RED.key)


def test_war_selects_boss_and_awards_relic_after_victory():
    started = _started(seed=0)
    war = choose_event_option(started, "war")
    assert war == choose_event_option(_started(seed=0), "war")
    assert war.boss_encounter_deck == started.boss_encounter_deck
    assert war.pending_event_encounter in (THE_GUARDIAN, HEXAGHOST, SLIME_BOSS)
    assert war.event_resolved and war.pending_event_encounter_reward.relic
    assert {choose_event_option(_started(seed=seed), "war").pending_event_encounter.key
            for seed in range(30)} == {
                THE_GUARDIAN.key, HEXAGHOST.key, SLIME_BOSS.key}
    combat = begin_combat(war, war.pending_event_encounter)
    combat.enemy_hp = 0
    finished = finish_combat(war, combat)
    assert finished.pending_event_encounter is None
    assert finished.pending_relic_rewards == (ANCHOR.key,)
    assert finished.pending_gold_rewards == ()


def test_registry_and_encoder_capture_boss_pool_and_resource_effects():
    assert EVENTS[MIND_BLOOM.key] is MIND_BLOOM
    tokens = mechanic_tokens(MIND_BLOOM)
    assert any(token.kind == 220 and token.probability == 1 / 3
               for token in tokens)
    for effect, resource in ((EffectType.LOSE_HP, Resource.PLAYER_HP),
                             (EffectType.UPGRADE_MASTER_DECK_CARDS,
                              Resource.MASTER_DECK_CARDS),
                             (EffectType.GAIN_GOLD, Resource.PLAYER_GOLD),
                             (EffectType.HEAL_TO_MAX_HP, Resource.PLAYER_HP),
                             (EffectType.GAIN_RANDOM_CURSES,
                              Resource.MASTER_DECK_CARDS),
                             (EffectType.GAIN_RANDOM_RELIC_REWARDS,
                              Resource.OWNED_RELICS)):
        assert any(token.effect_type == effect and token.resource == resource
                   for token in tokens)
