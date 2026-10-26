from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, PlayCard, UseRelic, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.powers import AKABEKO as AKABEKO_POWER
from spire_rl.game.content.board_game.relics import AKABEKO, RELICS


def test_akabeko_relic_can_be_activated_once_before_attack():
    assert RELICS[AKABEKO.key] is AKABEKO
    state = new_game(deck=(), cards=CARDS, relics=(AKABEKO,),
                     enemy_attack=0)
    state.hand = ["BGDefend_R", "BGStrike_R"]
    assert UseRelic(0) in legal_actions(state)
    activated = step(state, UseRelic(0))
    assert activated.player_strength == 1
    assert activated.power_stacks[AKABEKO_POWER.key] == 1
    assert UseRelic(0) not in legal_actions(activated)
    skilled = step(activated, PlayCard(0))
    assert skilled.player_strength == 1
    attacked = step(skilled, PlayCard(0))
    assert attacked.enemy_hp == skilled.enemy_hp - 2
    assert attacked.player_strength == 0
    assert AKABEKO_POWER.key not in attacked.power_stacks


def test_akabeko_relic_at_strength_cap_consumes_without_reduction():
    state = new_game(deck=(), cards=CARDS, relics=(AKABEKO,),
                     enemy_attack=0)
    state.hand = ["BGStrike_R"]
    state.player_strength = 8
    activated = step(state, UseRelic(0))
    assert activated.player_strength == 8
    attacked = step(activated, PlayCard(0))
    assert attacked.player_strength == 8
    assert AKABEKO_POWER.key not in attacked.power_stacks


def test_akabeko_relic_encoder_links_activation_to_power():
    tokens = mechanic_tokens(AKABEKO)
    assert any(token.effect_type == EffectType.APPLY_POWER for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_NEXT_ATTACK_STRENGTH
               for token in tokens)


def test_akabeko_strength_waits_for_attack_across_turns():
    state = new_game(deck=(), cards=CARDS, relics=(AKABEKO,),
                     enemy_hp=10, enemy_attack=0)
    state.hand = ["BGStrike_R"]
    activated = step(state, UseRelic(0))
    next_turn = step(activated, EndTurn())
    assert next_turn.player_strength == 1
    assert AKABEKO_POWER.key in next_turn.power_stacks
    assert UseRelic(0) not in legal_actions(next_turn)
    assert "BGStrike_R" in next_turn.hand
    attacked = step(next_turn, PlayCard(next_turn.hand.index("BGStrike_R")))
    assert (attacked.enemy_hp, attacked.player_strength) == (8, 0)
