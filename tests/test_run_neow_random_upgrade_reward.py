"""BGNeowReward's active GU option pays Gold, then upgrades two cards."""

import math
from dataclasses import replace

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import EffectType, Resource, choose_neow_blessing, new_run
from spire_rl.game.content.board_game.cards import (DEFEND_RED, STRIKE_RED,
                                                    BASH)
from spire_rl.game.neow import neow_card_options


OPTION = neow_card_options("-r -5 GU")[2]


def _run(deck: tuple[str, ...], gold: int = 5):
    cards = {card.key: card for card in (STRIKE_RED, DEFEND_RED, BASH)}
    return replace(new_run(deck, cards, player_hp=10, gold=gold,
                           event_seed=31),
                   neow_blessing_offered=True,
                   neow_blessing_options=(OPTION,))


def test_random_upgrade_option_pays_gold_and_upgrades_two_physical_cards():
    state = _run((STRIKE_RED.key, DEFEND_RED.key, BASH.key))
    result = choose_neow_blessing(state, 0)
    assert result.gold == 2
    assert len(result.deck) == 3
    assert sum(key.endswith("+") for key in result.deck) == 2
    assert choose_neow_blessing(state, 0).deck == result.deck
    assert result.neow_blessing_options == ()


def test_random_upgrade_takes_only_available_copy_after_gold_payment():
    state = _run((STRIKE_RED.key,), gold=1)
    result = choose_neow_blessing(state, 0)
    assert result.gold == 0
    assert result.deck == (STRIKE_RED.upgrade.key,)


def test_random_upgrade_neow_option_encodes_cost_and_random_master_deck_gain():
    tokens = mechanic_tokens(OPTION)
    assert any(token.effect_type == EffectType.LOSE_GOLD_UP_TO
               and token.resource == Resource.PLAYER_GOLD
               and token.amount == math.log1p(3) for token in tokens)
    assert any(token.effect_type == EffectType.UPGRADE_RANDOM_MASTER_DECK_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS
               and token.amount == math.log1p(2) for token in tokens)
    assert SemanticEntityEncoder()(OPTION).shape == (64,)
