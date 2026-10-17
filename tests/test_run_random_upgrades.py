"""Random event upgrades use controlled run RNG and distinct model mechanics."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           choose_event_option, enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import BASH, DEFEND_RED, STRIKE_RED


EVENT = EventDefinition("random upgrade", (EventOptionDefinition("gamble", (
    Effect(EffectType.UPGRADE_RANDOM_MASTER_DECK_CARDS, 2, Target.SELF),
)),))


def _run(seed: int):
    originals = (STRIKE_RED, DEFEND_RED, BASH)
    return start_event(enter_room(new_run(
        tuple(card.key for card in originals),
        {card.key: card for card in originals}, player_hp=10,
        event_seed=seed), RoomKind.EVENT), EVENT)


def test_random_upgrade_is_seeded_without_revealing_choice_to_action():
    first = _run(7)
    chosen = choose_event_option(first, "gamble")
    assert chosen.deck == choose_event_option(_run(7), "gamble").deck
    assert sum(key.endswith("+") for key in chosen.deck) == 2
    assert chosen.event_rng_state != first.event_rng_state
    assert first.deck == (STRIKE_RED.key, DEFEND_RED.key, BASH.key)
    outcomes = {choose_event_option(_run(seed), "gamble").deck
                for seed in range(16)}
    assert len(outcomes) > 1


def test_random_upgrade_takes_all_available_cards_when_fewer_than_count():
    state = start_event(enter_room(new_run((STRIKE_RED.key,),
                                           {STRIKE_RED.key: STRIKE_RED},
                                           player_hp=5, event_seed=3),
                                   RoomKind.EVENT), EVENT)
    result = choose_event_option(state, "gamble")
    assert result.deck == (STRIKE_RED.upgrade.key,)
    assert result.event_rng_state != state.event_rng_state


def test_random_upgrade_model_input_distinguishes_it_from_chosen_upgrade():
    tokens = mechanic_tokens(EVENT)
    assert any(token.effect_type == EffectType.UPGRADE_RANDOM_MASTER_DECK_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
    chosen = EventDefinition("chosen", (EventOptionDefinition("pick", (
        Effect(EffectType.UPGRADE_MASTER_DECK_CARDS, 2, Target.SELF),
    )),))
    assert mechanic_tokens(EVENT) != mechanic_tokens(chosen)
