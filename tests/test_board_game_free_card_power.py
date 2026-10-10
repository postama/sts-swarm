from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Resource, Target, Trigger, legal_actions, new_game,
                           step)
from spire_rl.game.content.board_game.powers import FREE_CARD, POWERS


GRANT = CardDefinition("grant-free", 0, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=FREE_CARD),
))
COSTLY = CardDefinition("costly", 2, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
))
DOUBLE_GRANT = CardDefinition("grant-free-twice", 0, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=FREE_CARD),
))
CARDS = {card.key: card for card in (GRANT, COSTLY, DOUBLE_GRANT)}


def test_free_card_power_waives_next_play_and_caps_at_one_use():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [GRANT.key, GRANT.key, COSTLY.key, COSTLY.key]
    twice = step(step(state, PlayCard(0)), PlayCard(0))
    assert twice.power_stacks[FREE_CARD.key] == 1
    twice.energy = 0
    assert PlayCard(0) in legal_actions(twice)
    used = step(twice, PlayCard(0))
    assert used.enemy_hp == 8
    assert used.energy == 0
    assert FREE_CARD.key not in used.power_stacks
    assert PlayCard(0) not in legal_actions(used)


def test_free_card_power_expires_when_unspent():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [GRANT.key]
    powered = step(state, PlayCard(0))
    assert FREE_CARD.key not in step(powered, EndTurn()).power_stacks


def test_free_card_power_caps_simultaneous_stacks_at_one():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [DOUBLE_GRANT.key]
    assert step(state, PlayCard(0)).power_stacks[FREE_CARD.key] == 1


def test_free_card_power_registered_and_encodes_cost_waiver():
    assert POWERS[FREE_CARD.key] is FREE_CARD
    tokens = mechanic_tokens(FREE_CARD)
    assert any(token.effect_type == EffectType.GRANT_NEXT_CARD_FREE
               and token.resource == Resource.CARD_COST for token in tokens)
    assert any(token.trigger == Trigger.END_TURN for token in tokens)
